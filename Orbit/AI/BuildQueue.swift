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
    /// iOS cut the build short in the background (or the network dropped): it starts over when Orbit is active.
    case paused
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

    var isActive: Bool { self == .queued || self == .handedOff || self == .paused || isRunning }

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
        case .paused: "Paused – tap to resume"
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
    /// iOS paused the build in the background: it waits behind the pill and resumes when Orbit is active.
    func buildPaused(_ build: MiniAppBuild)
}

/// One generation of a mini-app, owned by the queue so closing its sheet never cancels it.
@MainActor
@Observable
final class MiniAppBuild: Identifiable {
    let id: UUID
    let request: MiniAppRequest
    /// The saved mini-app being changed: the base for saving, so a sync meanwhile becomes a conflict.
    let original: MiniAppManifest?
    /// The deployment of `original` the edit started from, captured when it was queued.
    fileprivate(set) var baseVersion: OrbitEditBase?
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
    fileprivate(set) var startedAt = Date()
    fileprivate(set) var finishedAt: Date?
    /// When this attempt went to T3 Code: `t3MaxWait` counts from here.
    @ObservationIgnored fileprivate var handedOffAt = Date()
    /// Where it builds and why; nil until it starts.
    fileprivate(set) var decision: BuildDecision?
    /// The T3 Code thread building it.
    fileprivate(set) var t3Task: T3Task?
    /// Shown in the status sheet, such as why T3 Code builds in "No project".
    fileprivate(set) var notice: String?
    /// The notice is about a dropped connection or a pause, and goes once the build gets through.
    @ObservationIgnored fileprivate var noticeIsTransient = false

    var route: BuildRoute? { decision?.route }

    /// nil for a build restored after a relaunch: the queue makes one when it starts.
    @ObservationIgnored fileprivate var generator: MiniAppGenerator?
    @ObservationIgnored fileprivate weak var observer: (any BuildObserver)?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?
    /// Raised when the build switches route: a run from before stops applying its results.
    @ObservationIgnored fileprivate var attempt = 0
    /// Network failures in a row while Orbit was on screen; an Orbit build retries a few before it fails.
    @ObservationIgnored fileprivate var transientFailures = 0
    /// A queued retry waits until then.
    @ObservationIgnored fileprivate var notBefore: Date?
    /// Orbit became active: a T3 Code build checks its thread now instead of after the interval.
    @ObservationIgnored fileprivate var pollNow = false

    fileprivate init(id: UUID = UUID(), request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator?) {
        self.id = id
        self.request = request
        self.original = original
        self.generator = generator
        title = original?.name ?? Self.shortTitle(request.instruction)
    }

    fileprivate func named(_ manifest: MiniAppManifest) {
        title = manifest.name
    }

    fileprivate func setTransientNotice(_ text: String) {
        notice = text
        noticeIsTransient = true
    }

    fileprivate func clearTransientNotice() {
        guard noticeIsTransient else { return }
        notice = nil
        noticeIsTransient = false
    }

    fileprivate func restored(_ record: BuildRecord) {
        title = record.title
        baseVersion = record.baseVersion
        startedAt = record.startedAt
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

    /// Publishes the app to Executor and installs it; returns the installed manifest (its id is Executor's). Offline it
    /// keeps a draft and throws `OrbitPublishError.pending`.
    /// The third argument is the deployment the edit started from.
    @ObservationIgnored var save: @MainActor (MiniAppManifest, MiniAppManifest?, OrbitEditBase?) async throws -> MiniAppManifest = { manifest, _, _ in
        manifest
    }
    /// The installed deployment of an app, captured when an edit is queued.
    @ObservationIgnored var installedVersion: @MainActor (String) -> OrbitEditBase? = { _ in nil }
    /// The ids saved apps use now; a new app's id is checked against them when it saves, not when it was queued.
    @ObservationIgnored var takenIDs: @MainActor () -> Set<String> = { [] }
    /// The sources a mini-app reads that Orbit may not read.
    @ObservationIgnored var missingAccess: @MainActor (MiniAppManifest) async -> [Permission] = { _ in [] }
    /// A background build finished (done or failed).
    @ObservationIgnored var finished: @MainActor (MiniAppBuild) -> Void = { _ in }
    /// Holds background time for a running Orbit build (title, expiration handler); see `BuildBackgroundWork`.
    @ObservationIgnored var beginBackgroundWork: @MainActor (String, @escaping @MainActor () -> Void) -> BuildBackgroundWork = { _, _ in
        BuildBackgroundWork()
    }
    /// Orbit is on screen: a network failure is retried at once rather than paused until the owner returns.
    @ObservationIgnored var isAppActive: @MainActor () -> Bool = { true }
    /// Running builds survive a relaunch.
    @ObservationIgnored var store: (any BuildStoring)?
    /// The generator for a build restored after a relaunch.
    @ObservationIgnored var makeGenerator: (@MainActor () throws -> MiniAppGenerator)?
    /// The wait after the nth network failure in a row.
    @ObservationIgnored var backoff: (Int) -> Duration = TransientFailure.backoff
    /// Network failures an Orbit build retries on screen before it fails.
    @ObservationIgnored var maxRetries = 3
    /// A build was sent to the background (the first time is when to ask for notifications).
    @ObservationIgnored var movedToBackground: @MainActor () -> Void = {}
    /// Event names only.
    @ObservationIgnored var log: @MainActor (String) -> Void = { _ in }
    /// T3 Code, when Orbit can reach it: bigger apps go there.
    @ObservationIgnored var t3: (any T3AppBuilding)?
    /// How often a T3 Code build checks its thread and syncs.
    @ObservationIgnored var t3PollInterval: Duration = .seconds(15)
    /// Checks after T3 Code says the thread ended before the build fails for want of the app: a late sync still counts.
    @ObservationIgnored var t3EndedChecks = 8
    /// How long after the hand-off Orbit stops checking a T3 Code build and fails it; the app still finishes it when
    /// it arrives later.
    @ObservationIgnored var t3MaxWait: TimeInterval = 4 * 60 * 60
    @ObservationIgnored var now: @MainActor () -> Date = { Date() }

    /// The builds that run, or ran, without a sheet: the home pill and the Builds list.
    var background: [MiniAppBuild] {
        builds.filter(\.inBackground)
    }

    /// Adds a build; it starts when no other is running.
    @discardableResult
    func enqueue(_ request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator,
                 observer: (any BuildObserver)?) -> MiniAppBuild {
        let build = MiniAppBuild(request: request, original: original, generator: generator)
        build.baseVersion = original.flatMap { installedVersion($0.id) }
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
        guard build.state.isActive, ![.dataAccess, .adding, .handedOff, .paused].contains(build.state) else { return }
        build.observer = observer
        build.inBackground = false
    }

    func cancel(_ build: MiniAppBuild) {
        guard build.state.isActive else { return }
        stopThread(of: build, reason: nil)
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
        build.transientFailures = 0
        build.notBefore = nil
        build.missingData = nil
        build.finishedAt = nil
        build.attempt += 1
        build.t3Task = nil
        build.state = .queued
        log("Build: retried")
        pump()
    }

    /// A paused build starts over now.
    func resume(_ build: MiniAppBuild) {
        guard build.state == .paused else { return }
        build.notBefore = nil
        build.state = .queued
        log("Build: resumed")
        pump()
    }

    /// Orbit is on screen again: paused builds start over, T3 Code builds check their thread at once.
    func becameActive() {
        for build in builds {
            if build.state == .paused {
                build.transientFailures = 0
                resume(build)
            } else if build.state == .handedOff {
                build.pollNow = true
            }
        }
    }

    /// Picks up the builds that ran when Orbit last quit: T3 Code builds poll their thread again (or launch it, if
    /// the launch never answered; the request id keeps T3 Code from starting it twice), Orbit builds wait as paused.
    func restore() {
        guard let store else { return }
        let records = store.load().filter { record in !builds.contains { $0.id == record.id } }
        for record in records {
            let target: MiniAppRequest.Target = record.original.map { .replace(id: $0.id, version: $0.version) }
                ?? .new(existingIDs: takenIDs())
            let build = MiniAppBuild(id: record.id, request: MiniAppRequest(instruction: record.instruction, current: record.original,
                                                                             target: target),
                                     original: record.original, generator: nil)
            build.restored(record)
            build.inBackground = true
            build.decision = BuildDecision(route: record.route, reason: .restored)
            build.t3Task = record.t3Task
            build.state = record.route == .t3 ? .queued : .paused
            builds.append(build)
        }
        guard !records.isEmpty else { return }
        log("Build: restored \(records.count)")
        pump()
    }

    /// iOS is about to take the background time: the build stops cleanly and resumes when Orbit is active.
    private func pauseForBackground(_ build: MiniAppBuild, attempt: Int) {
        guard build.attempt == attempt, build.state.isRunning || build.state == .queued else { return }
        build.attempt += 1
        build.task?.cancel()
        build.task = nil
        pause(build, notice: "iOS paused the build while Orbit was in the background. It continues when you open Orbit.")
        log("Build: paused, background time ran out")
        pump()
    }

    private func pause(_ build: MiniAppBuild, notice: String) {
        build.state = .paused
        build.setTransientNotice(notice)
        let observer = build.observer
        build.observer = nil
        if !build.inBackground {
            build.inBackground = true
            movedToBackground()
        }
        observer?.buildPaused(build)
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
        if build.route == .t3, t3?.arrived(source: T3AppBuildRequest.source(buildID: build.id)) != nil {
            Task { await checkArrivals() }
            return
        }
        let target: BuildRoute = build.route == .t3 ? .orbit : .t3
        stopThread(of: build, reason: T3AppBuildRequest.switchedToOrbitReason)
        build.attempt += 1
        build.task?.cancel()
        build.task = nil
        build.t3Task = nil
        build.notice = nil
        build.noticeIsTransient = false
        build.missingData = nil
        build.finishedAt = nil
        build.transientFailures = 0
        build.notBefore = nil
        build.decision = BuildDecision(route: target, reason: .switched)
        build.state = .queued
        log("Build: switched to \(target.rawValue)")
        pump()
    }

    private func stopThread(of build: MiniAppBuild, reason: String?) {
        guard let task = build.t3Task, let t3 else { return }
        Task { await t3.stop(task, reason: reason) }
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
            if let notBefore = build.notBefore, notBefore > .now { continue }
            guard running < maxConcurrent else { break }
            running += 1
            build.state = .writing
            build.observer?.buildProgressed(build)
            build.task = Task { [weak self] in await self?.run(build) }
        }
        persist()
    }

    /// Saves the builds still under way, so a relaunch picks them up.
    private func persist() {
        store?.save(builds.filter { $0.state.isActive }.map { build in
            BuildRecord(id: build.id, instruction: build.request.instruction, original: build.original, title: build.title,
                        route: build.route ?? .orbit, t3Task: build.t3Task, startedAt: build.startedAt, baseVersion: build.baseVersion)
        })
    }

    /// The task a build runs in, for callers that wait for it.
    func task(of build: MiniAppBuild) -> Task<Void, Never>? {
        build.task
    }

    private func run(_ build: MiniAppBuild) async {
        let attempt = build.attempt
        let work = beginBackgroundWork(build.title) { [weak self] in self?.pauseForBackground(build, attempt: attempt) }
        work.progress(0.05, BuildState.writing.title)
        defer {
            work.end(build.state == .done)
            if build.attempt == attempt, !build.state.isActive { build.task = nil }
            pump()
        }
        var request = build.request
        request.allowsHandOff = build.decision?.allowsHandOff == true && t3?.isAvailable == true
        do {
            if build.generator == nil {
                guard let makeGenerator else { throw CancellationError() }
                build.generator = try makeGenerator()
            }
            var manifest = try await build.generator!.generate(request) { generatorStep in
                Task { @MainActor in
                    guard build.attempt == attempt, build.state == .writing || build.state == .validating else { return }
                    build.state = generatorStep == .writing ? .writing : .validating
                    work.progress(build.state == .writing ? 0.1 : 0.6, build.state.title)
                    build.observer?.buildProgressed(build)
                }
            }
            guard build.attempt == attempt, build.state.isActive else { return }
            if case .new(let existing) = build.request.target {
                MiniAppGenerator.apply(.new(existingIDs: existing.union(takenIDs())), to: &manifest)
            }
            build.named(manifest)
            build.state = .dataAccess
            work.progress(0.8, BuildState.dataAccess.title)
            build.observer?.buildProgressed(build)
            build.missingAccess = await missingAccess(manifest)
            guard build.attempt == attempt, build.state == .dataAccess else { return }
            build.state = .adding
            work.progress(0.9, BuildState.adding.title)
            if let published = t3?.arrived(source: T3AppBuildRequest.source(buildID: build.id)) {
                manifest = published
                build.named(manifest)
                log("Build: T3 Code had published the app, kept it")
            } else {
                do {
                    manifest = try await save(manifest, build.original, build.baseVersion)
                } catch OrbitPublishError.needsT3 {
                    throw HandOffToT3(reason: "The app has server tools or its own files.")
                }
                guard build.attempt == attempt, build.state == .adding else { return }
                build.named(manifest)
            }
            build.manifest = manifest
            build.finishedAt = Date()
            build.state = .done
            build.clearTransientNotice()
            work.progress(1, BuildState.done.title)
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
        } catch where TransientFailure.isTransient(error) && build.attempt == attempt && build.state.isActive {
            retryLater(build, error: error, step: build.state)
        } catch {
            guard build.attempt == attempt, build.state.isActive else { return }
            if let observer = build.observer {
                build.state = .failed(BuildStatusText.failure(step: build.state, message: MiniAppComposer.message(for: error)))
                builds.removeAll { $0 === build }
                observer.buildFailed(build, error: error)
                return
            }
            build.missingData = error as? MissingData
            build.finishedAt = Date()
            build.state = .failed(build.missingData?.message
                ?? BuildStatusText.failure(step: build.state, message: MiniAppComposer.message(for: error)))
            log("Build: failed in background")
            finished(build)
        }
    }

    /// The network dropped: on screen the build tries again after a pause, a few times; in the background it
    /// waits as paused until Orbit is active.
    private func retryLater(_ build: MiniAppBuild, error: any Error, step: BuildState) {
        build.attempt += 1
        build.task = nil
        let message = MiniAppComposer.message(for: error)
        guard isAppActive() else {
            pause(build, notice: "The connection dropped while Orbit was in the background. It continues when you open Orbit.")
            log("Build: paused, connection lost in background")
            return
        }
        build.transientFailures += 1
        guard build.transientFailures <= maxRetries else {
            build.finishedAt = Date()
            build.state = .failed(BuildStatusText.failure(step: step, message: message))
            log("Build: failed after retries")
            if let observer = build.observer {
                builds.removeAll { $0 === build }
                observer.buildFailed(build, error: error)
            } else {
                finished(build)
            }
            return
        }
        let delay = backoff(build.transientFailures)
        build.setTransientNotice("No connection, trying again shortly. (\(message))")
        build.notBefore = .now.addingTimeInterval(Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18)
        build.state = .queued
        log("Build: connection lost, retrying")
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            self?.pump()
        }
    }

    // MARK: T3 Code

    /// Hands the build to T3 Code behind the pill: a watching sheet lets go of it.
    private func startT3(_ build: MiniAppBuild) {
        build.state = .handedOff
        build.handedOffAt = now()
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

    /// Launches the thread (unless a restored build has one), then checks it and syncs until the app arrives. Only
    /// T3 Code saying the thread failed, or ended without the app, fails the build: a check that cannot reach
    /// T3 Code (Orbit was suspended, the network dropped, Executor timed out) just waits and tries again.
    private func runT3(_ build: MiniAppBuild, attempt: Int) async {
        guard let t3 else { return fallBackToOrbit(build, attempt: attempt, notice: "T3 Code isn't connected, so Orbit builds it.") }
        let source = T3AppBuildRequest.source(buildID: build.id)
        do {
            if build.t3Task == nil {
                let launched = try await launchT3(build, t3: t3, source: source, attempt: attempt)
                guard build.attempt == attempt else {
                    await t3.stop(launched.task, reason: build.route == .orbit ? T3AppBuildRequest.switchedToOrbitReason : nil)
                    return
                }
                build.t3Task = launched.task
                build.clearTransientNotice()
                if let notice = launched.notice { build.notice = notice }
                persist()
                log("Build: T3 Code thread started")
            }
            var endedChecks = 0
            var failures = 0
            while true {
                try await waitForCheck(build, failures: failures)
                guard build.attempt == attempt else { return }
                build.pollNow = false
                if let task = build.t3Task {
                    do {
                        let updated = try await t3.refresh(task)
                        guard build.attempt == attempt else { return }
                        build.t3Task = updated
                        build.clearTransientNotice()
                        failures = 0
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        guard build.attempt == attempt else { return }
                        failures += 1
                        build.setTransientNotice("Can't reach T3 Code right now; Orbit keeps checking. (\(MiniAppComposer.message(for: error)))")
                        log("Build: T3 Code check failed, retrying")
                    }
                }
                let published = await t3.published(source: source)
                guard build.attempt == attempt else { return }
                if let manifest = published {
                    await finishT3(build, manifest: manifest, attempt: attempt)
                    return
                }
                if now().timeIntervalSince(build.handedOffAt) >= t3MaxWait {
                    return failT3(build, message: "Timed out: Orbit stopped checking. Open the thread in T3 Code; "
                        + "the app still lands in Apps if it publishes.")
                }
                guard let task = build.t3Task else { continue }
                switch Self.threadOutcome(task.status) {
                case .running:
                    endedChecks = 0
                case .failed:
                    return failT3(build, message: "T3 Code reported the thread as \(task.status). Open the thread to see why.")
                case .ended:
                    // A few more rounds for a late sync, then it failed.
                    endedChecks += 1
                    if endedChecks >= t3EndedChecks {
                        let status = BuildStatusText.threadStatus(task.status).lowercased()
                        return failT3(build, message: "T3 Code stopped (\(status)) without publishing the app. Open the thread to see why.")
                    }
                }
            }
        } catch is CancellationError {
        } catch {
            guard build.attempt == attempt else { return }
            switch build.decision?.reason {
            case .override?, .switched?:
                failT3(build, message: "Starting the T3 Code thread failed: \(MiniAppComposer.message(for: error))")
            default:
                // Orbit chose T3 Code, the owner didn't: build it here rather than fail.
                fallBackToOrbit(build, attempt: attempt, notice: "T3 Code didn't answer, so Orbit builds it.")
            }
        }
    }

    enum ThreadOutcome: Equatable {
        case running, ended, failed
    }

    /// What a `t3_thread_read` status means for the build. Statuses Orbit does not know count as running.
    nonisolated static func threadOutcome(_ status: String) -> ThreadOutcome {
        switch status {
        case "failed", "error", "errored": .failed
        case "idle", "completed", "interrupted", "cancelled", "rolled_back": .ended
        default: .running
        }
    }

    /// The launch, again after a pause when the network drops: the build id is the request id, so T3 Code starts
    /// the thread once even when an answer got lost. On screen it gives up after a few tries; in the background it
    /// waits for Orbit to come back.
    private func launchT3(_ build: MiniAppBuild, t3: any T3AppBuilding, source: String,
                          attempt: Int) async throws -> (task: T3Task, notice: String?) {
        var failures = 0
        while true {
            do {
                return try await t3.launch(build.request, source: source, requestID: build.id)
            } catch where TransientFailure.isTransient(error) {
                guard build.attempt == attempt else { throw CancellationError() }
                if isAppActive() { failures += 1 }
                guard failures <= maxRetries else { throw error }
                build.setTransientNotice("Can't reach T3 Code right now; Orbit keeps trying. (\(MiniAppComposer.message(for: error)))")
                log("Build: T3 Code launch failed, retrying")
                try await waitForCheck(build, failures: max(failures, 1))
                guard build.attempt == attempt else { throw CancellationError() }
                build.pollNow = false
            }
        }
    }

    /// The poll interval, or the backoff after failures; ends early when Orbit becomes active.
    private func waitForCheck(_ build: MiniAppBuild, failures: Int) async throws {
        let wait = failures > 0 ? max(t3PollInterval, backoff(failures)) : t3PollInterval
        let deadline = ContinuousClock.now + wait
        while ContinuousClock.now < deadline, !build.pollNow {
            try await Task.sleep(for: min(.seconds(1), deadline - ContinuousClock.now))
        }
    }

    /// An app that arrived through any sync finishes its T3 Code build, even one whose checks lost track or failed.
    func checkArrivals() async {
        guard let t3 else { return }
        for build in builds where Self.awaitsArrival(route: build.route, state: build.state) {
            guard let manifest = t3.arrived(source: T3AppBuildRequest.source(buildID: build.id)) else { continue }
            build.attempt += 1
            build.task?.cancel()
            build.task = nil
            build.state = .handedOff
            log("Build: T3 Code app arrived through sync")
            await finishT3(build, manifest: manifest, attempt: build.attempt)
        }
    }

    /// A T3 Code build that an arriving app finishes: still waiting in any form (handed off, queued, paused) or
    /// failed, so switching a build whose app already came never starts it again.
    nonisolated static func awaitsArrival(route: BuildRoute?, state: BuildState) -> Bool {
        guard route == .t3 else { return false }
        if case .failed = state { return true }
        return state.isActive && !state.isRunning
    }

    #if DEBUG
    /// For tests: a state the queue only passes through, such as a queued T3 Code build.
    func setState(_ state: BuildState, of build: MiniAppBuild) {
        build.task?.cancel()
        build.task = nil
        build.state = state
    }
    #endif

    private func finishT3(_ build: MiniAppBuild, manifest: MiniAppManifest, attempt: Int) async {
        build.named(manifest)
        build.missingAccess = await missingAccess(manifest)
        guard build.attempt == attempt, build.state == .handedOff else { return }
        build.manifest = manifest
        build.finishedAt = Date()
        build.state = .done
        build.clearTransientNotice()
        build.task = nil
        persist()
        log("Build: T3 Code published the app")
        finished(build)
    }

    private func failT3(_ build: MiniAppBuild, message: String) {
        build.finishedAt = Date()
        build.state = .failed(message)
        build.task = nil
        persist()
        log("Build: T3 Code build failed")
        finished(build)
    }

    private func fallBackToOrbit(_ build: MiniAppBuild, attempt: Int, notice: String) {
        guard build.attempt == attempt else { return }
        build.attempt += 1
        build.task = nil
        build.decision = BuildDecision(route: .orbit, reason: .t3Unavailable)
        build.notice = notice
        build.noticeIsTransient = false
        build.state = .queued
        log("Build: T3 Code unavailable, building in Orbit")
        pump()
    }
}
