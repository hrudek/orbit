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
    /// A coding agent builds it on the owner's server; done when the app arrives through Executor sync.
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
        case .handedOff: "Building on your server"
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
    /// The build went to a coding agent: it runs on behind the pill.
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
    /// When this attempt went to the coding agent: `agentMaxWait` counts from here.
    @ObservationIgnored fileprivate var handedOffAt = Date()
    /// Where it builds and why; nil until it starts.
    fileprivate(set) var decision: BuildDecision?
    /// The coding agent's thread or session building it.
    fileprivate(set) var agentTask: AgentTask?
    /// Names the agent launch: the T3 Code request id and the OpenCode session and message ids. A replay of the
    /// same launch reuses it; a manual retry gets a new one, so it never touches the earlier thread or session.
    fileprivate(set) var launchID: UUID
    /// The agent it was handed to; nil while it builds in Orbit.
    fileprivate(set) var codingAgent: CodingAgent?
    /// Shown in the status sheet, such as why Orbit builds it after all.
    fileprivate(set) var notice: String?
    /// The notice is about a dropped connection or a pause, and goes once the build gets through.
    @ObservationIgnored fileprivate var noticeIsTransient = false

    var route: BuildRoute? { decision?.route }

    /// "T3 Code" or "OpenCode", for the messages of an agent build.
    var agentName: String { (codingAgent ?? .t3Code).title }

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
    /// Orbit became active: an agent build checks its thread now instead of after the interval.
    @ObservationIgnored fileprivate var pollNow = false

    fileprivate init(id: UUID = UUID(), request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator?) {
        self.id = id
        self.request = request
        self.original = original
        self.generator = generator
        launchID = id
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
        launchID = record.launchID ?? record.id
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
    /// The coding agent, when Orbit can reach it: complex apps go there.
    @ObservationIgnored var agent: (any AgentAppBuilding)?
    /// How often an agent build checks its thread and syncs.
    @ObservationIgnored var agentPollInterval: Duration = .seconds(15)
    /// Checks after the agent says the thread ended before the build fails for want of the app: a late sync still counts.
    @ObservationIgnored var agentEndedChecks = 8
    /// How long after the hand-off Orbit stops checking an agent build and fails it; the app still finishes it when
    /// it arrives later.
    @ObservationIgnored var agentMaxWait: TimeInterval = 4 * 60 * 60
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
        build.agentTask = nil
        build.launchID = UUID()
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

    /// Orbit is on screen again: paused builds start over, agent builds check their thread at once.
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

    /// Picks up the builds that ran when Orbit last quit: agent builds poll their thread again (or launch it, if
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
            build.agentTask = record.agentTask
            build.state = record.route == .agent ? .queued : .paused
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

    /// Whether the status sheet offers "Build in Orbit instead" for an agent build.
    func canSwitch(_ build: MiniAppBuild) -> Bool {
        guard build.state.isActive || build.failure != nil, ![.dataAccess, .adding].contains(build.state) else { return false }
        return build.route == .agent
    }

    /// "Build in Orbit instead": the agent stops and its thread is cleaned up before the same request starts in
    /// Orbit, so it never runs twice.
    func switchRoute(_ build: MiniAppBuild) {
        guard canSwitch(build) else { return }
        if agent?.arrived(source: AgentBuildPrompt.source(buildID: build.id)) != nil {
            Task { await checkArrivals() }
            return
        }
        stopThread(of: build, reason: AgentBuildPrompt.switchedToOrbitReason)
        build.attempt += 1
        build.task?.cancel()
        build.task = nil
        build.agentTask = nil
        build.codingAgent = nil
        build.notice = nil
        build.noticeIsTransient = false
        build.missingData = nil
        build.finishedAt = nil
        build.transientFailures = 0
        build.notBefore = nil
        build.decision = BuildDecision(route: .orbit, reason: .switched)
        build.state = .queued
        log("Build: switched to orbit")
        pump()
    }

    private func stopThread(of build: MiniAppBuild, reason: String?) {
        guard let task = build.agentTask, let agent else { return }
        agent.end(task, stop: true, reason: reason)
    }

    private func decide(_ build: MiniAppBuild) -> BuildDecision {
        let editing = build.request.current
        let builtByAgent = build.original.map { agent?.isBuiltByAgent($0.id) ?? false } ?? false
        return BuildRouter.decide(instruction: build.request.instruction, editing: editing, editedAppBuiltByAgent: builtByAgent,
                                  agentAvailable: agent?.isAvailable ?? false)
    }

    private func pump() {
        for build in builds where build.state == .queued && build.task == nil {
            if build.decision == nil {
                build.decision = decide(build)
                log("Build: routed to \(build.decision!.route.rawValue)")
            }
            if build.route == .agent { startAgent(build) }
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
                        route: build.route ?? .orbit, agentTask: build.agentTask, startedAt: build.startedAt, baseVersion: build.baseVersion,
                        launchID: build.launchID)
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
        request.allowsHandOff = build.decision?.allowsHandOff == true && agent?.isAvailable == true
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
            if let published = agent?.arrived(source: AgentBuildPrompt.source(buildID: build.id)) {
                manifest = published
                build.named(manifest)
                log("Build: the agent had published the app, kept it")
            } else {
                do {
                    manifest = try await save(manifest, build.original, build.baseVersion)
                } catch OrbitPublishError.needsT3 {
                    throw HandOffToAgent(reason: "The app has server tools or its own files.")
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
        } catch let handOff as HandOffToAgent {
            guard build.attempt == attempt, build.state.isActive else { return }
            build.attempt += 1
            build.task = nil
            build.decision = BuildDecision(route: .agent, reason: .model(handOff.reason))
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

    // MARK: Coding agent

    /// Hands the build to the coding agent behind the pill: a watching sheet lets go of it.
    private func startAgent(_ build: MiniAppBuild) {
        build.state = .handedOff
        build.handedOffAt = now()
        build.missingData = nil
        build.codingAgent = build.agentTask?.codingAgent ?? agent?.agent
        let observer = build.observer
        build.observer = nil
        if !build.inBackground {
            build.inBackground = true
            movedToBackground()
        }
        observer?.buildHandedOff(build)
        let attempt = build.attempt
        build.task = Task { [weak self] in await self?.runAgent(build, attempt: attempt) }
    }

    /// Launches the thread (unless a restored build has one), then checks it and syncs until the app arrives. Only
    /// the agent saying the thread failed, or ended without the app, fails the build: a check that cannot reach
    /// it (Orbit was suspended, the network dropped, Executor timed out) just waits and tries again.
    private func runAgent(_ build: MiniAppBuild, attempt: Int) async {
        guard let agent else { return fallBackToOrbit(build, attempt: attempt, notice: "No coding agent is connected, so Orbit builds it.") }
        let name = build.agentName
        let source = AgentBuildPrompt.source(buildID: build.id)
        do {
            if build.agentTask == nil {
                let created = try await launchAgent(build, attempt: attempt) {
                    try await agent.create(build.request, source: source, requestID: build.launchID)
                }
                guard build.attempt == attempt else {
                    agent.end(created, stop: true, reason: build.route == .orbit ? AgentBuildPrompt.switchedToOrbitReason : nil)
                    return
                }
                build.agentTask = created
                build.codingAgent = created.codingAgent
                persist()
                log("Build: \(name) \(created.codingAgent.taskNoun) created")
            }
            if let task = build.agentTask, task.status == AgentTask.created {
                let started = try await launchAgent(build, attempt: attempt) {
                    try await agent.start(task, request: build.request, source: source)
                }
                guard build.attempt == attempt else { return }
                build.agentTask = started
                persist()
            }
            build.clearTransientNotice()
            var endedChecks = 0
            var failures = 0
            while true {
                try await waitForCheck(build, failures: failures)
                guard build.attempt == attempt else { return }
                build.pollNow = false
                if let task = build.agentTask {
                    do {
                        let updated = try await agent.refresh(task)
                        guard build.attempt == attempt else { return }
                        build.agentTask = updated
                        build.clearTransientNotice()
                        failures = 0
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        guard build.attempt == attempt else { return }
                        failures += 1
                        build.setTransientNotice("Can't reach \(name) right now; Orbit keeps checking. (\(MiniAppComposer.message(for: error)))")
                        log("Build: agent check failed, retrying")
                    }
                }
                let published = await agent.published(source: source)
                guard build.attempt == attempt else { return }
                if let manifest = published {
                    await finishAgent(build, manifest: manifest, attempt: attempt)
                    return
                }
                if now().timeIntervalSince(build.handedOffAt) >= agentMaxWait {
                    return failAgent(build, message: "Timed out: Orbit stopped checking \(name).")
                }
                guard let task = build.agentTask else { continue }
                switch Self.threadOutcome(task.status) {
                case .running:
                    endedChecks = 0
                case .failed:
                    return failAgent(build, message: "\(name) reported the \(task.codingAgent.taskNoun) as \(task.status).")
                case .ended:
                    // A few more rounds for a late sync, then it failed.
                    endedChecks += 1
                    if endedChecks >= agentEndedChecks {
                        let status = BuildStatusText.threadStatus(task.status).lowercased()
                        return failAgent(build, message: "\(name) stopped (\(status)) without publishing the app.")
                    }
                }
            }
        } catch is CancellationError {
        } catch {
            // The router chose the agent, the owner didn't: build it here rather than fail.
            fallBackToOrbit(build, attempt: attempt, notice: "\(name) didn't answer, so Orbit builds it.")
        }
    }

    enum ThreadOutcome: Equatable {
        case running, ended, failed
    }

    /// What a thread status means for the build. Statuses Orbit does not know count as running.
    nonisolated static func threadOutcome(_ status: String) -> ThreadOutcome {
        switch status {
        case "failed", "error", "errored": .failed
        case "idle", "completed", "interrupted", "cancelled", "rolled_back": .ended
        default: .running
        }
    }

    /// A launch step, again after a pause when the network drops: the build id is the request id, so T3 Code starts
    /// the thread once even when an answer got lost. On screen it gives up after a few tries; in the background it
    /// waits for Orbit to come back.
    private func launchAgent(_ build: MiniAppBuild, attempt: Int, _ step: () async throws -> AgentTask) async throws -> AgentTask {
        var failures = 0
        while true {
            do {
                return try await step()
            } catch where TransientFailure.isTransient(error) {
                guard build.attempt == attempt else { throw CancellationError() }
                if isAppActive() { failures += 1 }
                guard failures <= maxRetries else { throw error }
                build.setTransientNotice("Can't reach \(build.agentName) right now; Orbit keeps trying. (\(MiniAppComposer.message(for: error)))")
                log("Build: agent launch failed, retrying")
                try await waitForCheck(build, failures: max(failures, 1))
                guard build.attempt == attempt else { throw CancellationError() }
                build.pollNow = false
            }
        }
    }

    /// The poll interval, or the backoff after failures; ends early when Orbit becomes active.
    private func waitForCheck(_ build: MiniAppBuild, failures: Int) async throws {
        let wait = failures > 0 ? max(agentPollInterval, backoff(failures)) : agentPollInterval
        let deadline = ContinuousClock.now + wait
        while ContinuousClock.now < deadline, !build.pollNow {
            try await Task.sleep(for: min(.seconds(1), deadline - ContinuousClock.now))
        }
    }

    /// An app that arrived through any sync finishes its agent build, even one whose checks lost track or failed.
    func checkArrivals() async {
        guard let agent else { return }
        for build in builds where Self.awaitsArrival(route: build.route, state: build.state) {
            guard let manifest = agent.arrived(source: AgentBuildPrompt.source(buildID: build.id)) else { continue }
            build.attempt += 1
            build.task?.cancel()
            build.task = nil
            build.state = .handedOff
            log("Build: agent app arrived through sync")
            await finishAgent(build, manifest: manifest, attempt: build.attempt)
        }
    }

    /// An agent build that an arriving app finishes: still waiting in any form (handed off, queued, paused) or
    /// failed, so switching a build whose app already came never starts it again.
    nonisolated static func awaitsArrival(route: BuildRoute?, state: BuildState) -> Bool {
        guard route == .agent else { return false }
        if case .failed = state { return true }
        return state.isActive && !state.isRunning
    }

    #if DEBUG
    /// For tests: a state the queue only passes through, such as a queued agent build.
    func setState(_ state: BuildState, of build: MiniAppBuild) {
        build.task?.cancel()
        build.task = nil
        build.state = state
    }
    #endif

    private func finishAgent(_ build: MiniAppBuild, manifest: MiniAppManifest, attempt: Int) async {
        build.named(manifest)
        build.missingAccess = await missingAccess(manifest)
        guard build.attempt == attempt, build.state == .handedOff else { return }
        build.manifest = manifest
        build.finishedAt = Date()
        build.state = .done
        build.clearTransientNotice()
        build.task = nil
        cleanUpAgent(of: build)
        persist()
        log("Build: agent published the app")
        finished(build)
    }

    private func failAgent(_ build: MiniAppBuild, message: String) {
        build.finishedAt = Date()
        build.state = .failed(message)
        build.task = nil
        cleanUpAgent(of: build)
        persist()
        log("Build: agent build failed")
        finished(build)
    }

    /// The build ended: the T3 Code thread is archived, the OpenCode session deleted.
    private func cleanUpAgent(of build: MiniAppBuild) {
        guard let task = build.agentTask, let agent else { return }
        agent.end(task, stop: false, reason: nil)
    }

    private func fallBackToOrbit(_ build: MiniAppBuild, attempt: Int, notice: String) {
        guard build.attempt == attempt else { return }
        build.attempt += 1
        build.task = nil
        stopThread(of: build, reason: AgentBuildPrompt.switchedToOrbitReason)
        build.agentTask = nil
        build.decision = BuildDecision(route: .orbit, reason: .agentUnavailable)
        build.codingAgent = nil
        build.notice = notice
        build.noticeIsTransient = false
        build.state = .queued
        log("Build: agent unavailable, building in Orbit")
        pump()
    }
}
