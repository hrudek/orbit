import Foundation

/// What a grant names. Most actions are granted by id. Actions that reach other apps are granted per
/// target, so a synced update that changes the shortcut or the link asks again: `system.runShortcut|<name>`,
/// `system.openURL|https://example.com` (scheme and host) or `system.openURL|mailto:`.
public struct ActionGrant: Hashable, Sendable, Identifiable {
    public var spec: ActionSpec
    public var target: String?

    public init(spec: ActionSpec, target: String? = nil) {
        self.spec = spec
        self.target = target
    }

    public init?(key: String) {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard let spec = parts.first.flatMap(ActionCatalog.spec) else { return nil }
        self.init(spec: spec, target: parts.count == 2 ? parts[1] : nil)
    }

    /// The grant an action with these resolved parameters needs.
    public init(spec: ActionSpec, params: [String: ActionValue]) {
        switch spec.id {
        case "system.runShortcut": self.init(spec: spec, target: params["name"]?.text ?? "")
        case "system.openURL": self.init(spec: spec, target: Self.linkTarget(params["url"]?.text))
        default: self.init(spec: spec)
        }
    }

    /// Whether the grant depends on a parameter, so the action itself is never granted as a whole.
    public static func isTargeted(_ spec: ActionSpec) -> Bool {
        spec.id == "system.runShortcut" || spec.id == "system.openURL"
    }

    /// `scheme://host` for web-like links, `scheme:` for the others.
    public static func linkTarget(_ text: String?) -> String {
        guard let text, let url = URL(string: text), let scheme = url.scheme else { return "" }
        if let host = url.host(), !host.isEmpty { return "\(scheme)://\(host.lowercased())" }
        return "\(scheme):"
    }

    public var key: String {
        target.map { "\(spec.id)|\($0)" } ?? spec.id
    }

    public var id: String { key }

    /// Completes "<Mini-app> wants to: …".
    public var text: String {
        switch (spec.id, target) {
        case ("system.runShortcut", let name?): "run the Shortcut “\(name)”"
        case ("system.openURL", let link?): "open \(link) links"
        default: spec.grantText
        }
    }
}

/// The owner's per-mini-app grants. A grant covers the actions of one category that the mini-app
/// used when the owner allowed it: a new version that adds an action in that category asks again,
/// and so does a different shortcut or link host. The app only; widgets and the watch never run actions.
public final class ActionGrantStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "miniApp.actionGrants") {
        self.defaults = defaults
        self.key = key
    }

    /// Mini-app id → granted keys (`ActionGrant.key`).
    private var all: [String: Set<String>] {
        get {
            (defaults.data(forKey: key)).flatMap { try? JSONDecoder().decode([String: Set<String>].self, from: $0) } ?? [:]
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue.filter { !$0.value.isEmpty }), forKey: key)
        }
    }

    public func isGranted(_ grant: ActionGrant, for appID: String) -> Bool {
        !grant.spec.needsGrant || all[appID]?.contains(grant.key) == true
    }

    public func grant(_ grants: [ActionGrant], for appID: String) {
        var stored = all
        stored[appID, default: []].formUnion(grants.filter(\.spec.needsGrant).map(\.key))
        all = stored
    }

    /// Categories the mini-app holds a grant for, in catalog order.
    public func categories(for appID: String) -> [ActionCategory] {
        let categories = Set(grants(for: appID).map(\.spec.category))
        return ActionCategory.allCases.filter(categories.contains)
    }

    public func grants(for appID: String) -> [ActionGrant] {
        (all[appID] ?? []).compactMap(ActionGrant.init(key:)).sorted { $0.key < $1.key }
    }

    public func revoke(_ category: ActionCategory, for appID: String) {
        var stored = all
        stored[appID] = stored[appID]?.filter { ActionGrant(key: $0)?.spec.category != category }
        all = stored
    }

    public func revokeAll(for appID: String) {
        var stored = all
        stored[appID] = nil
        all = stored
    }

    /// Mini-app ids with at least one grant.
    public var appIDs: [String] {
        all.keys.sorted()
    }
}

/// One action about to run: its spec, the checked parameters and how the manifest gave them.
public struct ActionStep: Sendable {
    public var spec: ActionSpec
    public var params: [String: ActionValue]
    public var invocation: MiniAppInvocation

    public init(spec: ActionSpec, params: [String: ActionValue], invocation: MiniAppInvocation) {
        self.spec = spec
        self.params = params
        self.invocation = invocation
    }

    public var grant: ActionGrant {
        ActionGrant(spec: spec, params: params)
    }

    /// A shortcut that gets text typed into a field or read from data: the owner sees it every time.
    public var passesInputToShortcut: Bool {
        guard spec.id == "system.runShortcut" else { return false }
        switch invocation.params["input"] {
        case .input?, .data?: return true
        default: return false
        }
    }
}

/// What has to happen before a list of actions runs.
public struct ActionPlan: Sendable {
    public var steps: [ActionStep]

    public init(_ steps: [ActionStep]) {
        self.steps = steps
    }

    public var specs: [ActionSpec] {
        steps.map(\.spec)
    }

    /// Categories the owner still has to allow. One sheet covers what the mini-app can do there: every
    /// untargeted action of `manifest` in the category, and the targeted grants this run needs.
    public func missingGrants(for manifest: MiniAppManifest, in store: ActionGrantStore) -> [ActionCategory: [ActionGrant]] {
        let missing = steps.map(\.grant).filter { !store.isGranted($0, for: manifest.id) }
        guard !missing.isEmpty else { return [:] }
        let categories = Set(missing.map(\.spec.category))
        var grants = manifest.actionIDs.compactMap(ActionCatalog.spec)
            .filter { categories.contains($0.category) && $0.needsGrant && !ActionGrant.isTargeted($0) }
            .map { ActionGrant(spec: $0) }
        for grant in missing where !grants.contains(grant) { grants.append(grant) }
        return Dictionary(grouping: grants, by: \.spec.category)
    }

    /// Destructive actions always ask, every time, and so does a shortcut that gets text from an input or data.
    public var needsConfirmation: Bool {
        steps.contains { $0.spec.destructive || $0.passesInputToShortcut }
    }

    public var confirmationTitle: String {
        steps.filter { $0.spec.destructive || $0.passesInputToShortcut }.map(\.spec.title).joined(separator: ", ")
    }

    public func confirmationMessage(appName: String) -> String {
        var parts: [String] = []
        let destructive = steps.filter(\.spec.destructive).map(\.spec.title)
        if !destructive.isEmpty { parts.append("\(appName) wants to: \(destructive.joined(separator: ", ")). This can't be undone.") }
        for step in steps where step.passesInputToShortcut {
            let name = step.params["name"]?.text ?? ""
            let input = step.params["input"]?.text.map { "“\($0)”" } ?? "no text"
            parts.append("\(appName) wants to run the Shortcut “\(name)” with \(input).")
        }
        return parts.joined(separator: "\n")
    }
}

/// At most `perApp` actions a minute per mini-app and `perAction` of the same action.
public struct ActionRateLimiter: Sendable {
    public var perApp: Int
    public var perAction: Int
    public var window: TimeInterval
    private var history: [String: [Date]] = [:]

    public init(perApp: Int = ActionCatalog.perMiniAppPerMinute, perAction: Int = ActionCatalog.perActionPerMinute, window: TimeInterval = 60) {
        self.perApp = perApp
        self.perAction = perAction
        self.window = window
    }

    /// Records the actions and returns true when all of them fit; records nothing otherwise.
    public mutating func allow(_ actions: [String], app: String, now: Date = .now) -> Bool {
        let since = now.addingTimeInterval(-window)
        func recent(_ key: String) -> Int {
            history[key]?.filter { $0 > since }.count ?? 0
        }
        guard recent(app) + actions.count <= perApp else { return false }
        for (action, count) in Dictionary(grouping: actions, by: { $0 }).mapValues(\.count) {
            guard recent("\(app)|\(action)") + count <= perAction else { return false }
        }
        for key in [app] + actions.map({ "\(app)|\($0)" }) {
            history[key] = (history[key] ?? []).filter { $0 > since }
        }
        history[app]! += Array(repeating: now, count: actions.count)
        for action in actions {
            history["\(app)|\(action)"]!.append(now)
        }
        return true
    }
}

/// What actions created, so "undo last" and "delete last" only ever touch the same mini-app's entries.
public struct ActionJournalEntry: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case health, event, reminder
    }

    public var id: UUID
    public var appID: String
    public var action: String
    public var kind: Kind
    /// Health: sample UUIDs; EventKit: the item identifier.
    public var identifiers: [String]
    /// Health: the sample type of each identifier.
    public var types: [String]
    public var date: Date

    public init(id: UUID = UUID(), appID: String, action: String, kind: Kind, identifiers: [String], types: [String] = [], date: Date = .now) {
        self.id = id
        self.appID = appID
        self.action = action
        self.kind = kind
        self.identifiers = identifiers
        self.types = types
        self.date = date
    }
}

public final class ActionJournal: @unchecked Sendable {
    public static let shared = ActionJournal(url: OrbitShared.containerURL.appending(path: "ActionJournal.json"))
    public static let maxEntries = 500

    public let url: URL
    private let lock = NSLock()

    public init(url: URL) {
        self.url = url
    }

    public func entries() -> [ActionJournalEntry] {
        lock.withLock { read() }
    }

    private func read() -> [ActionJournalEntry] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([ActionJournalEntry].self, from: $0) } ?? []
    }

    private func write(_ entries: [ActionJournalEntry]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }

    public func append(_ entry: ActionJournalEntry) {
        lock.withLock { write(Array((read() + [entry]).suffix(Self.maxEntries))) }
    }

    public func last(app: String, kind: ActionJournalEntry.Kind) -> ActionJournalEntry? {
        entries().last { $0.appID == app && $0.kind == kind }
    }

    public func remove(_ id: UUID) {
        lock.withLock { write(read().filter { $0.id != id }) }
    }

    public func removeAll(app: String) {
        lock.withLock { write(read().filter { $0.appID != app }) }
    }
}

extension MiniAppManifest {
    /// Every action id the layout's components run and the web page declares, in order, without duplicates.
    public var actionIDs: [String] {
        var seen = Set<String>()
        let ids = layout.allNodes.flatMap(\.invocations).map(\.action) + (web?.actions ?? [])
        return ids.filter { seen.insert($0).inserted }
    }

    /// Whether the mini-app writes anything or has state: then it is more than a view.
    public var isInteractive: Bool {
        layout.allNodes.contains { $0.content.isInteractive } || web?.actions.isEmpty == false
    }
}
