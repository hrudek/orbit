import Foundation
import Observation

/// Where one mini-app build is.
enum BuildState: Equatable, Sendable {
    /// Waits for the build before it.
    case queued
    /// The model writes the manifest.
    case writing
    /// Orbit checks it against the component catalog (and sends problems back for another round).
    case validating
    /// Which data sources the new mini-app needs that Orbit may not read yet.
    case dataAccess
    /// Saving and syncing: the app exists from here on, and the person deletes it if they don't like it.
    case adding
    /// T3 Code builds it on the owner's server; done when the app arrives through Executor sync.
    case handedOff
    case done
    case failed(String)
    case cancelled

    /// The pipeline steps, for "2/4".
    static let steps: [BuildState] = [.writing, .validating, .dataAccess, .adding]

    var isRunning: Bool {
        switch self {
        case .writing, .validating, .dataAccess, .adding: true
        default: false
        }
    }

    var isActive: Bool { self == .queued || self == .handedOff || isRunning }

    /// 1-based step number while running; the step count when done.
    var stepNumber: Int? {
        if self == .done { return Self.steps.count }
        return Self.steps.firstIndex(of: self).map { $0 + 1 }
    }

    var title: String {
        switch self {
        case .queued: "Waiting"
        case .writing: "Writing the manifest"
        case .validating: "Checking against the component catalog"
        case .dataAccess: "Checking data access"
        case .adding: "Adding to Apps"
        case .handedOff: "Building with T3 Code"
        case .done: "Ready"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }
}

/// The sheet that watches a build while it is open. Every build saves itself; a watching sheet hears about it to
/// open the new app.
@MainActor
protocol BuildObserver: AnyObject {
    func buildProgressed(_ build: MiniAppBuild)
    func buildFinished(_ build: MiniAppBuild, manifest: MiniAppManifest)
    func buildFailed(_ build: MiniAppBuild, error: any Error)
    /// The build went to T3 Code: it runs on behind the pill.
    func buildHandedOff(_ build: MiniAppBuild)
}

/// One generation of a mini-app, owned by the queue so closing its sheet never cancels it.
@MainActor
@Observable
final class MiniAppBuild: Identifiable {
    let id = UUID()
    let request: MiniAppRequest
    /// The saved mini-app being changed: the base for saving, so a sync meanwhile becomes a conflict.
    let original: MiniAppManifest?
    /// "Sleep" for an edit, a short form of the request for a new one until the manifest names it.
    private(set) var title: String
    fileprivate(set) var state = BuildState.queued
    /// The build runs on without a sheet and saves itself when done.
    fileprivate(set) var inBackground = false
    /// The saved mini-app, once done.
    fileprivate(set) var manifest: MiniAppManifest?
    /// Sources the saved mini-app reads that Orbit may not read yet.
    fileprivate(set) var missingAccess: [Permission] = []
    /// The request needs data no key provides, for a failed build.
    fileprivate(set) var missingData: MissingData?
    let startedAt = Date()
    fileprivate(set) var finishedAt: Date?
    /// Where it builds and why; nil until it starts.
    fileprivate(set) var decision: BuildDecision?
    /// The T3 Code thread building it.
    fileprivate(set) var t3Task: T3Task?
    /// Shown in the status sheet, such as why T3 Code builds in "No project".
    fileprivate(set) var notice: String?

    var route: BuildRoute? { decision?.route }

    @ObservationIgnored fileprivate let generator: MiniAppGenerator
    @ObservationIgnored fileprivate weak var observer: (any BuildObserver)?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?
    /// Raised when the build switches route: a run from before stops applying its results.
    @ObservationIgnored fileprivate var attempt = 0

    fileprivate init(request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator) {
        self.request = request
        self.original = original
        self.generator = generator
        title = original?.name ?? Self.shortTitle(request.instruction)
    }

    fileprivate func named(_ manifest: MiniAppManifest) {
        title = manifest.name
    }

    /// The first few words of the request.
    nonisolated static func shortTitle(_ instruction: String) -> String {
        let words = instruction.split(whereSeparator: \.isWhitespace)
        let text = words.prefix(5).joined(separator: " ")
        return words.count > 5 ? text + " …" : text
    }

    var failure: String? {
        if case .failed(let message) = state { message } else { nil }
    }
}

/// Runs mini-app builds outside any sheet: one at a time (provider rate limits, and Apple Intelligence runs
/// one session at once), the rest wait. Every build checks data access, then saves and syncs the app: the new app is
/// the preview. A sheet watching the build then opens it; one in the background reports "ready".
@MainActor
@Observable
final class BuildQueue {
    private(set) var builds: [MiniAppBuild] = []
    @ObservationIgnored var maxConcurrent = 1

    /// Saves the app: store, widgets, Executor.
    @ObservationIgnored var save: @MainActor (MiniAppManifest, MiniAppManifest?) throws -> Void = { _, _ in }
    /// The ids saved apps use now; a new app's id is checked against them when it saves, not when it was queued.
    @ObservationIgnored var takenIDs: @MainActor () -> Set<String> = { [] }
    /// The sources a mini-app reads that Orbit may not read.
    @ObservationIgnored var missingAccess: @MainActor (MiniAppManifest) async -> [Permission] = { _ in [] }
    /// A background build finished (done or failed).
    @ObservationIgnored var finished: @MainActor (MiniAppBuild) -> Void = { _ in }
    /// Starts an iOS background task; the returned closure ends it.
    @ObservationIgnored var beginBackgroundTask: @MainActor () -> @MainActor () -> Void = { { } }
    /// A build was sent to the background (the first time is when to ask for notifications).
    @ObservationIgnored var movedToBackground: @MainActor () -> Void = {}
    /// Event names only.
    @ObservationIgnored var log: @MainActor (String) -> Void = { _ in }
    /// T3 Code, when Orbit can reach it: bigger apps go there.
    @ObservationIgnored var t3: (any T3AppBuilding)?
    /// How often a T3 Code build checks its thread and syncs.
    @ObservationIgnored var t3PollInterval: Duration = .seconds(15)

    /// The builds that run, or ran, without a sheet: the home pill and the Builds list.
    var background: [MiniAppBuild] {
        builds.filter(\.inBackground)
    }

    /// Adds a build; it starts when no other is running.
    @discardableResult
    func enqueue(_ request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator,
                 observer: (any BuildObserver)?) -> MiniAppBuild {
        let build = MiniAppBuild(request: request, original: original, generator: generator)
        build.observer = observer
        build.inBackground = observer == nil
        builds.append(build)
        log("Build: queued")
        if observer == nil { movedToBackground() }
        pump()
        return build
    }

    /// The sheet closed while the build runs: it goes on in the background.
    func moveToBackground(_ build: MiniAppBuild) {
        guard build.state.isActive, builds.contains(where: { $0 === build }) else { return }
        build.observer = nil
        build.inBackground = true
        log("Build: continued in background")
        movedToBackground()
    }

    /// The sheet for a running build opened again.
    func attach(_ build: MiniAppBuild, observer: any BuildObserver) {
        guard build.state.isActive, ![.dataAccess, .adding, .handedOff].contains(build.state) else { return }
        build.observer = observer
        build.inBackground = false
    }

    func cancel(_ build: MiniAppBuild) {
        guard build.state.isActive else { return }
        stopThread(of: build)
        build.attempt += 1
        build.task?.cancel()
        build.task = nil
        build.state = .cancelled
        build.observer = nil
        builds.removeAll { $0 === build }
        log("Build: cancelled")
        pump()
    }

    /// A failed background build, again from the start.
    func retry(_ build: MiniAppBuild) {
        guard case .failed = build.state else { return }
        build.missingData = nil
        build.finishedAt = nil
        build.attempt += 1
        build.t3Task = nil
        build.state = .queued
        log("Build: retried")
        pump()
    }

    /// Removes a finished or failed build from the list.
    func dismiss(_ build: MiniAppBuild) {
        guard !build.state.isActive else { return }
        builds.removeAll { $0 === build }
    }

    /// Whether the status sheet offers to build it the other way: back to Orbit always, to T3 Code when connected.
    func canSwitch(_ build: MiniAppBuild) -> Bool {
        guard build.state.isActive || build.failure != nil, ![.dataAccess, .adding].contains(build.state) else { return false }
        return build.route == .t3 || t3?.isAvailable == true
    }

    /// "Build in Orbit instead" or "Build with T3 Code instead": the running attempt stops (a T3 Code thread is
    /// interrupted) before the same request starts the other way, so it never runs twice.
    func switchRoute(_ build: MiniAppBuild) {
        guard canSwitch(build) else { return }
        let target: BuildRoute = build.route == .t3 ? .orbit : .t3
        stopThread(of: build)
        build.attempt += 1
        build.task?.cancel()
        build.task = nil
        build.t3Task = nil
        build.notice = nil
        build.missingData = nil
        build.finishedAt = nil
        build.decision = BuildDecision(route: target, reason: .switched)
        build.state = .queued
        log("Build: switched to \(target.rawValue)")
        pump()
    }

    private func stopThread(of build: MiniAppBuild) {
        guard let task = build.t3Task, let t3 else { return }
        Task { await t3.stop(task) }
    }

    private func decide(_ build: MiniAppBuild) -> BuildDecision {
        let editing = build.request.current
        let builtByT3 = build.original.map { t3?.isBuiltByT3($0.id) ?? false } ?? false
        return BuildRouter.decide(instruction: build.request.instruction, editing: editing, editedAppBuiltByT3: builtByT3,
                                  t3Available: t3?.isAvailable ?? false)
    }

    private func pump() {
        for build in builds where build.state == .queued && build.task == nil {
            if build.decision == nil {
                build.decision = decide(build)
                log("Build: routed to \(build.decision!.route.rawValue)")
            }
            if build.route == .t3 { startT3(build) }
        }
        var running = builds.filter { $0.task != nil && $0.state.isRunning }.count
        for build in builds where build.state == .queued && build.task == nil {
            guard running < maxConcurrent else { break }
            running += 1
            build.state = .writing
            build.observer?.buildProgressed(build)
            build.task = Task { [weak self] in await self?.run(build) }
        }
    }

    /// The task a build runs in, for callers that wait for it.
    func task(of build: MiniAppBuild) -> Task<Void, Never>? {
        build.task
    }

    private func run(_ build: MiniAppBuild) async {
        let attempt = build.attempt
        let endBackgroundTask = beginBackgroundTask()
        defer {
            endBackgroundTask()
            if build.attempt == attempt, !build.state.isActive { build.task = nil }
            pump()
        }
        var request = build.request
        request.allowsHandOff = build.decision?.allowsHandOff == true && t3?.isAvailable == true
        do {
            var manifest = try await build.generator.generate(request) { step in
                Task { @MainActor in
                    guard build.attempt == attempt, build.state == .writing || build.state == .validating else { return }
                    build.state = step == .writing ? .writing : .validating
                    build.observer?.buildProgressed(build)
                }
            }
            guard build.attempt == attempt, build.state.isActive else { return }
            if case .new(let existing) = build.request.target {
                MiniAppGenerator.apply(.new(existingIDs: existing.union(takenIDs())), to: &manifest)
            }
            build.named(manifest)
            build.state = .dataAccess
            build.observer?.buildProgressed(build)
            build.missingAccess = await missingAccess(manifest)
            guard build.attempt == attempt, build.state == .dataAccess else { return }
            build.state = .adding
            try save(manifest, build.original)
            build.manifest = manifest
            build.finishedAt = Date()
            build.state = .done
            if let observer = build.observer {
                builds.removeAll { $0 === build }
                observer.buildFinished(build, manifest: manifest)
                return
            }
            log("Build: finished in background")
            finished(build)
        } catch is CancellationError {
        } catch let handOff as HandOffToT3 {
            guard build.attempt == attempt, build.state.isActive else { return }
            build.attempt += 1
            build.task = nil
            build.decision = BuildDecision(route: .t3, reason: .model(handOff.reason))
            build.state = .queued
            log("Build: handed off by the model")
        } catch {
            guard build.attempt == attempt, build.state.isActive else { return }
            if let observer = build.observer {
                build.state = .failed(MiniAppComposer.message(for: error))
                builds.removeAll { $0 === build }
                observer.buildFailed(build, error: error)
                return
            }
            build.missingData = error as? MissingData
            build.finishedAt = Date()
            build.state = .failed(build.missingData?.message ?? MiniAppComposer.message(for: error))
            log("Build: failed in background")
            finished(build)
        }
    }

    // MARK: T3 Code

    /// Hands the build to T3 Code behind the pill: a watching sheet lets go of it.
    private func startT3(_ build: MiniAppBuild) {
        build.state = .handedOff
        build.missingData = nil
        let observer = build.observer
        build.observer = nil
        if !build.inBackground {
            build.inBackground = true
            movedToBackground()
        }
        observer?.buildHandedOff(build)
        let attempt = build.attempt
        build.task = Task { [weak self] in await self?.runT3(build, attempt: attempt) }
    }

    /// Launches the thread, then checks it and syncs until the app arrives or the thread ends without one.
    private func runT3(_ build: MiniAppBuild, attempt: Int) async {
        guard let t3 else { return fallBackToOrbit(build, attempt: attempt, notice: "T3 Code isn't connected, so Orbit builds it.") }
        let source = T3AppBuildRequest.source(buildID: build.id)
        do {
            let launched = try await t3.launch(build.request, source: source)
            guard build.attempt == attempt else {
                await t3.stop(launched.task)
                return
            }
            build.t3Task = launched.task
            build.notice = launched.notice
            log("Build: T3 Code thread started")
            var endedChecks = 0
            while true {
                try await Task.sleep(for: t3PollInterval)
                guard build.attempt == attempt else { return }
                if let task = build.t3Task, let updated = try? await t3.refresh(task), build.attempt == attempt {
                    build.t3Task = updated
                }
                let published = await t3.published(source: source)
                guard build.attempt == attempt else { return }
                if let manifest = published {
                    await finishT3(build, manifest: manifest, attempt: attempt)
                    return
                }
                // The thread ended without publishing: one more round for a late sync, then it failed.
                if let task = build.t3Task, !task.isActive {
                    endedChecks += 1
                    if endedChecks >= 2 {
                        let status = BuildStatusText.threadStatus(task.status).lowercased()
                        failT3(build, message: "T3 Code stopped (\(status)) without publishing the app. Open the thread to see why.")
                        return
                    }
                }
            }
        } catch is CancellationError {
        } catch {
            guard build.attempt == attempt else { return }
            switch build.decision?.reason {
            case .override?, .switched?:
                failT3(build, message: MiniAppComposer.message(for: error))
            default:
                // Orbit chose T3 Code, the owner didn't: build it here rather than fail.
                fallBackToOrbit(build, attempt: attempt, notice: "T3 Code didn't answer, so Orbit builds it.")
            }
        }
    }

    private func finishT3(_ build: MiniAppBuild, manifest: MiniAppManifest, attempt: Int) async {
        build.named(manifest)
        build.missingAccess = await missingAccess(manifest)
        guard build.attempt == attempt, build.state == .handedOff else { return }
        build.manifest = manifest
        build.finishedAt = Date()
        build.state = .done
        build.task = nil
        log("Build: T3 Code published the app")
        finished(build)
    }

    private func failT3(_ build: MiniAppBuild, message: String) {
        build.finishedAt = Date()
        build.state = .failed(message)
        build.task = nil
        log("Build: T3 Code build failed")
        finished(build)
    }

    private func fallBackToOrbit(_ build: MiniAppBuild, attempt: Int, notice: String) {
        guard build.attempt == attempt else { return }
        build.attempt += 1
        build.task = nil
        build.decision = BuildDecision(route: .orbit, reason: .t3Unavailable)
        build.notice = notice
        build.state = .queued
        log("Build: T3 Code unavailable, building in Orbit")
        pump()
    }
}
