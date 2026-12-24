import Foundation
import Observation

enum BuildState: Equatable, Sendable {
    case queued
    case writing
    case validating
    case dataAccess
    case adding
    case handedOff
    case paused
    case done
    case failed(String)
    case cancelled

    static let steps: [BuildState] = [.writing, .validating, .dataAccess, .adding]

    var isRunning: Bool {
        switch self {
        case .writing, .validating, .dataAccess, .adding: true
        default: false
        }
    }

    var isActive: Bool { self == .queued || self == .handedOff || self == .paused || isRunning }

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

@MainActor
protocol BuildObserver: AnyObject {
    func buildProgressed(_ build: MiniAppBuild)
    func buildFinished(_ build: MiniAppBuild, manifest: MiniAppManifest)
    func buildFailed(_ build: MiniAppBuild, error: any Error)
    func buildHandedOff(_ build: MiniAppBuild)
    func buildPaused(_ build: MiniAppBuild)
}

@MainActor
@Observable
final class MiniAppBuild: Identifiable {
    let id: UUID
    let request: MiniAppRequest
    let original: MiniAppManifest?
    fileprivate(set) var baseVersion: OrbitEditBase?
    private(set) var title: String
    fileprivate(set) var state = BuildState.queued
    fileprivate(set) var inBackground = false
    fileprivate(set) var manifest: MiniAppManifest?
    fileprivate(set) var missingAccess: [Permission] = []
    fileprivate(set) var missingData: MissingData?
    fileprivate(set) var startedAt = Date()
    fileprivate(set) var finishedAt: Date?
    @ObservationIgnored fileprivate var handedOffAt = Date()
    fileprivate(set) var decision: BuildDecision?
    fileprivate(set) var agentTask: AgentTask?
    fileprivate(set) var launchID: UUID
    fileprivate(set) var codingAgent: CodingAgent?
    fileprivate(set) var notice: String?
    @ObservationIgnored fileprivate var noticeIsTransient = false

    var route: BuildRoute? { decision?.route }

    var agentName: String { (codingAgent ?? .t3Code).title }

    @ObservationIgnored fileprivate var generator: MiniAppGenerator?
    @ObservationIgnored fileprivate weak var observer: (any BuildObserver)?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?
    @ObservationIgnored fileprivate var attempt = 0
    @ObservationIgnored fileprivate var transientFailures = 0
    @ObservationIgnored fileprivate var notBefore: Date?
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

    nonisolated static func shortTitle(_ instruction: String) -> String {
        let words = instruction.split(whereSeparator: \.isWhitespace)
        let text = words.prefix(5).joined(separator: " ")
        return words.count > 5 ? text + " …" : text
    }

    var failure: String? {
        if case .failed(let message) = state { message } else { nil }
    }
}

@MainActor
@Observable
final class BuildQueue {
    private(set) var builds: [MiniAppBuild] = []
    @ObservationIgnored var maxConcurrent = 1

    @ObservationIgnored var save: @MainActor (MiniAppManifest, MiniAppManifest?, OrbitEditBase?) async throws -> MiniAppManifest = { manifest, _, _ in
        manifest
    }
    @ObservationIgnored var installedVersion: @MainActor (String) -> OrbitEditBase? = { _ in nil }
    @ObservationIgnored var takenIDs: @MainActor () -> Set<String> = { [] }
    @ObservationIgnored var missingAccess: @MainActor (MiniAppManifest) async -> [Permission] = { _ in [] }
    @ObservationIgnored var finished: @MainActor (MiniAppBuild) -> Void = { _ in }
    @ObservationIgnored var beginBackgroundWork: @MainActor (String, @escaping @MainActor () -> Void) -> BuildBackgroundWork = { _, _ in
        BuildBackgroundWork()
    }
    @ObservationIgnored var isAppActive: @MainActor () -> Bool = { true }
    @ObservationIgnored var store: (any BuildStoring)?
    @ObservationIgnored var makeGenerator: (@MainActor () throws -> MiniAppGenerator)?
    @ObservationIgnored var backoff: (Int) -> Duration = TransientFailure.backoff
    @ObservationIgnored var maxRetries = 3
    @ObservationIgnored var movedToBackground: @MainActor () -> Void = {}
    @ObservationIgnored var log: @MainActor (String) -> Void = { _ in }
    @ObservationIgnored var agent: (any AgentAppBuilding)?
    @ObservationIgnored var agentPollInterval: Duration = .seconds(15)
    @ObservationIgnored var agentEndedChecks = 8
    @ObservationIgnored var agentMaxWait: TimeInterval = 4 * 60 * 60
    @ObservationIgnored var now: @MainActor () -> Date = { Date() }

    var background: [MiniAppBuild] {
        builds.filter(\.inBackground)
    }

    @discardableResult
    func enqueue(_ request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator,
                 observer: (any BuildObserver)?) -> MiniAppBuild {
        let build = MiniAppBuild(request: request, original: original, generator: generator)
        build.baseVersion = original.flatMap { installedVersion($0.id) }
        build.observer = observer
        build.inBackground = observer == nil
        add(build)
        return build
    }

    @discardableResult
    func enqueueAgent(_ request: MiniAppRequest, original: MiniAppManifest?) -> MiniAppBuild {
        let build = MiniAppBuild(request: request, original: original, generator: nil)
        build.baseVersion = original.flatMap { installedVersion($0.id) }
        build.decision = BuildDecision(route: .agent, reason: .chosen)
        build.inBackground = true
        add(build)
        return build
    }

    private func add(_ build: MiniAppBuild) {
        builds.append(build)
        log("Build: queued")
        if build.inBackground { movedToBackground() }
        pump()
    }

    func moveToBackground(_ build: MiniAppBuild) {
        guard build.state.isActive, builds.contains(where: { $0 === build }) else { return }
        build.observer = nil
        build.inBackground = true
        log("Build: continued in background")
        movedToBackground()
    }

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

    func resume(_ build: MiniAppBuild) {
        guard build.state == .paused else { return }
        build.notBefore = nil
        build.state = .queued
        log("Build: resumed")
        pump()
    }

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

    func dismiss(_ build: MiniAppBuild) {
        guard !build.state.isActive else { return }
        builds.removeAll { $0 === build }
    }

    func canSwitch(_ build: MiniAppBuild) -> Bool {
        guard build.state.isActive || build.failure != nil, ![.dataAccess, .adding].contains(build.state) else { return false }
        return build.route == .agent
    }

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

    private func persist() {
        store?.save(builds.filter { $0.state.isActive }.map { build in
            BuildRecord(id: build.id, instruction: build.request.instruction, original: build.original, title: build.title,
                        route: build.route ?? .orbit, agentTask: build.agentTask, startedAt: build.startedAt, baseVersion: build.baseVersion,
                        launchID: build.launchID)
        })
    }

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

    private func runAgent(_ build: MiniAppBuild, attempt: Int) async {
        guard let agent else { return failAgent(build, message: "No coding agent is connected.") }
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
                    endedChecks += 1
                    if endedChecks >= agentEndedChecks {
                        let status = BuildStatusText.threadStatus(task.status).lowercased()
                        return failAgent(build, message: "\(name) stopped (\(status)) without publishing the app.")
                    }
                }
            }
        } catch is CancellationError {
        } catch {
            guard build.attempt == attempt else { return }
            stopThread(of: build, reason: nil)
            build.agentTask = nil
            failAgent(build, message: "\(name) didn't start the build. \(MiniAppComposer.message(for: error))")
        }
    }

    enum ThreadOutcome: Equatable {
        case running, ended, failed
    }

    nonisolated static func threadOutcome(_ status: String) -> ThreadOutcome {
        switch status {
        case "failed", "error", "errored": .failed
        case "idle", "completed", "interrupted", "cancelled", "rolled_back": .ended
        default: .running
        }
    }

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

    private func waitForCheck(_ build: MiniAppBuild, failures: Int) async throws {
        let wait = failures > 0 ? max(agentPollInterval, backoff(failures)) : agentPollInterval
        let deadline = ContinuousClock.now + wait
        while ContinuousClock.now < deadline, !build.pollNow {
            try await Task.sleep(for: min(.seconds(1), deadline - ContinuousClock.now))
        }
    }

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

    nonisolated static func awaitsArrival(route: BuildRoute?, state: BuildState) -> Bool {
        guard route == .agent else { return false }
        if case .failed = state { return true }
        return state.isActive && !state.isRunning
    }

    #if DEBUG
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

    private func cleanUpAgent(of build: MiniAppBuild) {
        guard let task = build.agentTask, let agent else { return }
        agent.end(task, stop: false, reason: nil)
    }
}
