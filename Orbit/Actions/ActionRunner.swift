import Foundation
import Observation
import UIKit

/// Writes for one action. The live one talks to HealthKit, EventKit, Contacts and notifications;
/// the demo one (`-OrbitDemoData`) changes nothing.
protocol ActionPerforming: Sendable {
    func perform(_ spec: ActionSpec, _ params: [String: ActionValue], app: MiniAppManifest, journal: ActionJournal) async throws -> String
}

struct LiveActionPerformer: ActionPerforming {
    private let health = HealthWriter()
    private let eventKit = EventKitWriter()
    private let contacts = ContactsWriter()
    private let notifications = NotificationWriter()

    func perform(_ spec: ActionSpec, _ params: [String: ActionValue], app: MiniAppManifest, journal: ActionJournal) async throws -> String {
        switch spec.category {
        case .health: try await health.perform(spec, params, app: app, journal: journal)
        case .calendar, .reminders: try await eventKit.perform(spec, params, app: app, journal: journal)
        case .contacts: try await contacts.create(params)
        case .notifications: try await notifications.perform(spec, params, app: app)
        case .shortcuts, .local: throw ActionFailure("\(spec.id) runs in the app")
        }
    }
}

/// Screenshots and demos: every write succeeds without touching any store.
struct DemoActionPerformer: ActionPerforming {
    func perform(_ spec: ActionSpec, _ params: [String: ActionValue], app: MiniAppManifest, journal: ActionJournal) async throws -> String {
        try await Task.sleep(for: .milliseconds(150))
        return "\(spec.title) (demo, nothing saved)"
    }
}

/// Runs what a mini-app's components request. The manifest only asks; this decides: it checks every
/// parameter, asks the owner for a per-mini-app grant, confirms destructive actions, limits the rate,
/// asks iOS for permission at the moment of use and logs only action names and outcomes.
@MainActor
@Observable
final class ActionRunner {
    struct GrantRequest: Identifiable {
        let id = UUID()
        let app: MiniAppManifest
        let actions: [ActionCategory: [ActionGrant]]
        let reply: (Bool) -> Void
    }

    struct Confirmation: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let reply: (Bool) -> Void
    }

    struct Banner: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let success: Bool
    }

    var grantRequest: GrantRequest?
    var confirmation: Confirmation?
    var banner: Banner?
    /// Counts grant changes, so grant lists redraw.
    private(set) var grantsRevision = 0
    private var states: [String: MiniAppStateRecord] = [:]

    @ObservationIgnored let grants: ActionGrantStore
    @ObservationIgnored let journal: ActionJournal
    @ObservationIgnored private let stateStore: MiniAppStateStore
    @ObservationIgnored private let performer: any ActionPerforming
    @ObservationIgnored private let demoMode: Bool
    @ObservationIgnored private var limiter = ActionRateLimiter()
    /// The mini-apps that exist, as of the last prune; nil until the first one.
    @ObservationIgnored private var liveIDs: Set<String>?
    @ObservationIgnored private let log = OrbitLog(source: .app, category: "actions")
    /// A Health action saved something: read the mini-apps' Health keys again.
    @ObservationIgnored var healthWritten: (ActionSpec, [String: ActionValue]) -> Void = { _, _ in }
    /// A mini-app's state changed: reload its widgets.
    @ObservationIgnored var stateChanged: (String) -> Void = { _ in }

    init(demoMode: Bool, grants: ActionGrantStore = ActionGrantStore(), journal: ActionJournal = .shared,
         stateStore: MiniAppStateStore = .shared) {
        self.demoMode = demoMode
        self.grants = demoMode ? ActionGrantStore(defaults: UserDefaults(suiteName: "orbit.demo.grants") ?? .standard) : grants
        self.journal = journal
        self.stateStore = stateStore
        performer = demoMode ? DemoActionPerformer() : LiveActionPerformer()
    }

    // MARK: State

    func state(of app: MiniAppManifest) -> MiniAppStateRecord {
        if let record = states[app.id] { return record }
        return stateStore.load(app.id)
    }

    /// The app's snapshot with this mini-app's `state.*` values.
    func snapshot(_ base: DataSnapshot, for app: MiniAppManifest, now: Date = .now) -> DataSnapshot {
        base.with(state: state(of: app), specs: app.state, now: now)
    }

    private func applyState(_ action: String, _ params: [String: ActionValue], app: MiniAppManifest) throws {
        var record = state(of: app)
        try record.apply(action, params, specs: app.state ?? [:])
        try stateStore.save(record, for: app.id)
        states[app.id] = record
        stateChanged(app.id)
    }

    func removeState(of appID: String) {
        stateStore.remove(appID)
        states[appID] = nil
        journal.removeAll(app: appID)
        grants.revokeAll(for: appID)
        grantsRevision += 1
    }

    // MARK: Grants

    func revoke(_ category: ActionCategory, for appID: String) {
        grants.revoke(category, for: appID)
        grantsRevision += 1
        log.info("\(appID): revoked \(category.rawValue)")
    }

    func grantedCategories(for appID: String) -> [ActionCategory] {
        _ = grantsRevision
        return grants.categories(for: appID)
    }

    func grants(for appID: String) -> [ActionGrant] {
        _ = grantsRevision
        return grants.grants(for: appID)
    }

    /// Forgets grants, state and journal entries of mini-apps that are gone, so a later mini-app with the
    /// same id starts without them (Executor may delete one and publish another under its id).
    func prune(keeping ids: Set<String>) {
        liveIDs = ids
        let known = Set(grants.appIDs).union(stateStore.ids()).union(journal.entries().map(\.appID))
        for id in known.subtracting(ids) {
            removeState(of: id)
            log.info("\(id): removed grants and state of a deleted mini-app")
        }
    }

    // MARK: Running

    func handler(for app: MiniAppManifest, context: @escaping @MainActor @Sendable () -> DataContext) -> MiniAppActionHandler {
        MiniAppActionHandler { [weak self] actions, inputs in
            await self?.run(actions, app: app, inputs: inputs, context: context()) ?? false
        } setState: { [weak self] name, value in
            self?.set(name, to: value, app: app)
        }
    }

    /// A stepper or toggle bound to state.
    private func set(_ name: String, to value: StateValue, app: MiniAppManifest) {
        let (action, params): (String, [String: ActionValue]) = switch value {
        case .number(let number): ("state.setNumber", ["state": .text(name), "value": .number(number)])
        case .flag(let on): ("state.toggle", ["state": .text(name), "on": .bool(on)])
        case .text, .list: ("", [:])
        }
        do {
            try applyState(action, params, app: app)
        } catch {
            log.error("\(app.id): \(action) failed")
        }
    }

    func run(_ invocations: [MiniAppInvocation], app: MiniAppManifest, inputs: [String: ActionValue], context: DataContext) async -> Bool {
        guard !invocations.isEmpty, invocations.count <= ActionCatalog.actionsPerComponent else {
            return fail(app, "component", "This button runs too many actions.")
        }
        var steps: [ActionStep] = []
        for invocation in invocations {
            switch ActionResolver.resolve(invocation, inputs: inputs, context: context, state: app.state ?? [:]) {
            case .success(let (spec, params)): steps.append(ActionStep(spec: spec, params: params, invocation: invocation))
            // The message names the parameter and its range, never the value.
            case .failure(let failure): return fail(app, invocation.action, failure.message, outcome: "rejected (invalid parameters)")
            }
        }
        let plan = ActionPlan(steps)
        let names = plan.specs.map(\.id).joined(separator: ", ")

        let missing = plan.missingGrants(for: app, in: grants)
        if !missing.isEmpty {
            guard await ask({ reply in grantRequest = GrantRequest(app: app, actions: missing, reply: reply) }) else {
                log.info("\(app.id): \(names) not allowed by the owner")
                return false
            }
            // A sync may have deleted the mini-app while the sheet was open: grant nothing to a gone id.
            guard liveIDs?.contains(app.id) ?? true else { return fail(app, names, "This mini-app was removed.", outcome: "rejected (mini-app removed)") }
            grants.grant(missing.values.flatMap { $0 }, for: app.id)
            grantsRevision += 1
            log.info("\(app.id): granted \(missing.keys.map(\.rawValue).sorted().joined(separator: ", "))")
        }
        if plan.needsConfirmation {
            guard await ask({ reply in
                confirmation = Confirmation(title: "\(plan.confirmationTitle)?", message: plan.confirmationMessage(appName: app.name), reply: reply)
            }) else {
                log.info("\(app.id): \(names) canceled at confirmation")
                return false
            }
        }
        guard liveIDs?.contains(app.id) ?? true else { return fail(app, names, "This mini-app was removed.", outcome: "rejected (mini-app removed)") }
        guard limiter.allow(plan.specs.map(\.id), app: app.id) else {
            return fail(app, names, "Too many actions in a short time. Try again in a minute.", outcome: "rate-limited")
        }

        var message = ""
        for step in steps {
            let (spec, params) = (step.spec, step.params)
            do {
                message = try await perform(spec, params, app: app)
                log.info("\(app.id): \(spec.id) succeeded")
                if spec.category == .health { healthWritten(spec, params) }
            } catch let failure as ActionFailure {
                return fail(app, spec.id, failure.message)
            } catch {
                let code = (error as NSError).domain + " " + String((error as NSError).code)
                return fail(app, spec.id, "\(spec.title) failed: \(error.localizedDescription)", outcome: "failed (\(code))")
            }
        }
        if !message.isEmpty { show(message, success: true) }
        return true
    }

    private func perform(_ spec: ActionSpec, _ params: [String: ActionValue], app: MiniAppManifest) async throws -> String {
        switch spec.id {
        case _ where spec.id.hasPrefix("state."):
            try applyState(spec.id, params, app: app)
            return ""
        case "system.haptic":
            Self.haptic(params["style"]?.text ?? "success")
            return ""
        case "system.copy":
            UIPasteboard.general.string = params["text"]?.text
            return "Copied"
        case "system.openURL":
            guard let url = (params["url"]?.text).flatMap(URL.init(string:)) else { throw ActionFailure("The link is not valid.") }
            if demoMode { return "Would open a link (demo)" }
            guard await UIApplication.shared.open(url) else { throw ActionFailure("No app opens this link.") }
            return ""
        case "system.runShortcut":
            var components = URLComponents(string: "shortcuts://run-shortcut")!
            components.queryItems = [URLQueryItem(name: "name", value: params["name"]?.text)]
                + ((params["input"]?.text).map { [URLQueryItem(name: "input", value: "text"), URLQueryItem(name: "text", value: $0)] } ?? [])
            if demoMode { return "Would run a shortcut (demo)" }
            guard let url = components.url, await UIApplication.shared.open(url) else { throw ActionFailure("Shortcuts could not be opened.") }
            return ""
        default:
            return try await performer.perform(spec, params, app: app, journal: journal)
        }
    }

    private func ask(_ present: (@escaping (Bool) -> Void) -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            var answered = false
            present { allowed in
                guard !answered else { return }
                answered = true
                continuation.resume(returning: allowed)
            }
        }
    }

    private func fail(_ app: MiniAppManifest, _ action: String, _ message: String, outcome: String = "failed") -> Bool {
        log.error("\(app.id): \(action) \(outcome)")
        show(message, success: false)
        Self.haptic("error")
        return false
    }

    private func show(_ text: String, success: Bool) {
        let banner = Banner(text: text, success: success)
        self.banner = banner
        Task {
            try? await Task.sleep(for: .seconds(success ? 2 : 4))
            if self.banner == banner { self.banner = nil }
        }
    }

    static func haptic(_ style: String) {
        switch style {
        case "warning": UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case "error": UINotificationFeedbackGenerator().notificationOccurred(.error)
        case "light": UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "medium": UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case "heavy": UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case "selection": UISelectionFeedbackGenerator().selectionChanged()
        default: UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
