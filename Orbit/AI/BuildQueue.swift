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

    var isRunning: Bool {
        switch self {
        case .writing, .validating, .dataAccess, .adding: true
        default: false
        }
    }

    var isActive: Bool { self == .queued || self == .handedOff || self == .paused || isRunning }

    var title: String {
        switch self {
        case .queued: "Waiting"
        case .writing: "Writing the manifest"
        case .validating: "Checking against the component catalog"
        case .dataAccess: "Checking data access"
        case .adding: "Adding to the Library"
        case .handedOff: "Building on your server"
        case .paused: "Paused"
        case .done: "Ready"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }
}

@MainActor
@Observable
final class MiniAppBuild: Identifiable {
    let id: UUID
    let request: MiniAppRequest
    let original: MiniAppManifest?
    let route: BuildRoute
    fileprivate(set) var baseVersion: OrbitEditBase?
    private(set) var title: String
    fileprivate(set) var state = BuildState.queued
    fileprivate(set) var manifest: MiniAppManifest?
    fileprivate(set) var missingAccess: [Permission] = []
    fileprivate(set) var startedAt = Date()
    fileprivate(set) var finishedAt: Date?
    @ObservationIgnored fileprivate var handedOffAt = Date()
    fileprivate(set) var agentTask: AgentTask?
    fileprivate(set) var launchID: UUID
    fileprivate(set) var agentChoice: AgentChoice?
    fileprivate(set) var asksForAgent = false
    fileprivate(set) var notice: String?
    @ObservationIgnored fileprivate var noticeIsTransient = false

    var agentName: String { (agentChoice?.agent ?? agentTask?.codingAgent)?.title ?? "Coding agent" }

    @ObservationIgnored fileprivate var generator: MiniAppGenerator?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?
    @ObservationIgnored fileprivate var attempt = 0
    @ObservationIgnored fileprivate var transientFailures = 0
    @ObservationIgnored fileprivate var notBefore: Date?
    @ObservationIgnored fileprivate var pollNow = false

    fileprivate init(id: UUID = UUID(), request: MiniAppRequest, original: MiniAppManifest?, route: BuildRoute,
                     generator: MiniAppGenerator? = nil) {
        self.id = id
        self.request = request
        self.original = original
        self.route = route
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

    @ObservationIgnored var save: @MainActor (MiniAppManifest, MiniAppManifest?, OrbitEditBase?, UUID) async throws -> MiniAppManifest = { manifest, _, _, _ in
        manifest
    }
    @ObservationIgnored var hasDraft: @MainActor (UUID) -> Bool = { _ in false }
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
    @ObservationIgnored var enqueued: @MainActor () -> Void = {}
    @ObservationIgnored var log: @MainActor (String) -> Void = { _ in }
    @ObservationIgnored var agent: (any AgentAppBuilding)?
    @ObservationIgnored var agentPollInterval: Duration = .seconds(15)
    @ObservationIgnored var agentEndedChecks = 8
    @ObservationIgnored var agentMaxWait: TimeInterval = 4 * 60 * 60
    @ObservationIgnored var now: @MainActor () -> Date = { Date() }

    @discardableResult
    func enqueue(_ request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator) -> MiniAppBuild {
        add(MiniAppBuild(request: request, original: original, route: .orbit, generator: generator))
    }

    @discardableResult
    func enqueueAgent(_ request: MiniAppRequest, original: MiniAppManifest?) -> MiniAppBuild {
        let build = MiniAppBuild(request: request, original: original, route: .agent)
        build.agentChoice = agent?.choice
        return add(build)
    }

    private func add(_ build: MiniAppBuild) -> MiniAppBuild {
        build.baseVersion = build.original.flatMap { installedVersion($0.id) }
        builds.append(build)
        log("Build: queued for \(build.route == .agent ? "the coding agent" : "Orbit")")
        enqueued()
        pump()
        return build
    }

    func cancel(_ build: MiniAppBuild) {
        guard build.state.isActive else { return }
        stopThread(of: build)
        build.attempt += 1
        build.task?.cancel()
        build.task = nil
        build.state = .cancelled
        builds.removeAll { $0 === build }
        log("Build: cancelled")
        pump()
    }

    func retry(_ build: MiniAppBuild) {
        guard case .failed = build.state, !hasDraft(build.id) else { return }
        build.transientFailures = 0
        build.notBefore = nil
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
        build.asksForAgent = false
        build.state = .queued
        log("Build: resumed")
        pump()
    }

    func send(_ build: MiniAppBuild, to choice: AgentChoice) {
        guard build.asksForAgent else { return }
        build.agentChoice = choice
        build.launchID = UUID()
        resume(build)
    }

    func becameActive() {
        for build in builds where !build.asksForAgent {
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
                                     original: record.original, route: record.route)
            build.restored(record)
            build.agentTask = record.agentTask
            build.agentChoice = record.agentChoice ?? record.agentTask?.choice
            if record.asksForAgent == true {
                pauseForAgent(build)
            } else {
                build.state = record.route == .agent ? .queued : .paused
            }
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
    }

    func dismiss(_ build: MiniAppBuild) {
        guard !build.state.isActive else { return }
        builds.removeAll { $0 === build }
    }

    private func stopThread(of build: MiniAppBuild) {
        guard let task = build.agentTask, let agent else { return }
        agent.end(task, stop: true)
    }

    private func pump() {
        for build in builds where build.route == .agent && build.state == .queued && build.task == nil {
            startAgent(build)
        }
        var running = builds.filter { $0.task != nil && $0.state.isRunning }.count
        for build in builds where build.state == .queued && build.task == nil {
            if let notBefore = build.notBefore, notBefore > .now { continue }
            guard running < maxConcurrent else { break }
            running += 1
            build.state = .writing
            build.task = Task { [weak self] in await self?.run(build) }
        }
        persist()
    }

    private func persist() {
        store?.save(builds.filter { $0.state.isActive }.map { build in
            BuildRecord(id: build.id, instruction: build.request.instruction, original: build.original, title: build.title,
                        route: build.route, agentTask: build.agentTask, startedAt: build.startedAt, baseVersion: build.baseVersion,
                        launchID: build.launchID, agentChoice: build.agentChoice, asksForAgent: build.asksForAgent ? true : nil)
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
        do {
            guard !hasDraft(build.id) else { throw OrbitPublishError.failed("The app is written, but not published yet.") }
            if build.generator == nil {
                guard let makeGenerator else { throw CancellationError() }
                build.generator = try makeGenerator()
            }
            var manifest = try await build.generator!.generate(build.request) { generatorStep in
                Task { @MainActor in
                    guard build.attempt == attempt, build.state == .writing || build.state == .validating else { return }
                    build.state = generatorStep == .writing ? .writing : .validating
                    work.progress(build.state == .writing ? 0.1 : 0.6, build.state.title)
                }
            }
            guard build.attempt == attempt, build.state.isActive else { return }
            if case .new(let existing) = build.request.target {
                MiniAppGenerator.apply(.new(existingIDs: existing.union(takenIDs())), to: &manifest)
            }
            build.named(manifest)
            build.state = .dataAccess
            work.progress(0.8, BuildState.dataAccess.title)
            build.missingAccess = await missingAccess(manifest)
            guard build.attempt == attempt, build.state == .dataAccess else { return }
            build.state = .adding
            work.progress(0.9, BuildState.adding.title)
            manifest = try await save(manifest, build.original, build.baseVersion, build.id)
            work.progress(1, BuildState.done.title)
            published(build.id, manifest)
        } catch is CancellationError {
        } catch where TransientFailure.isTransient(error) && build.attempt == attempt && build.state.isActive {
            retryLater(build, error: error, step: build.state)
        } catch {
            guard build.attempt == attempt, build.state.isActive else { return }
            build.finishedAt = Date()
            build.state = .failed((error as? MissingData)?.message
                ?? BuildStatusText.failure(step: build.state, error: error))
            log("Build: failed")
            finished(build)
        }
    }

    func published(_ id: UUID, _ manifest: MiniAppManifest) {
        guard let build = builds.first(where: { $0.id == id }), build.state != .done else { return }
        build.attempt += 1
        build.task?.cancel()
        build.task = nil
        build.named(manifest)
        build.manifest = manifest
        build.finishedAt = Date()
        build.state = .done
        build.clearTransientNotice()
        log("Build: finished")
        finished(build)
        pump()
    }

    private func retryLater(_ build: MiniAppBuild, error: any Error, step: BuildState) {
        build.attempt += 1
        build.task = nil
        guard isAppActive() else {
            pause(build, notice: "The connection dropped while Orbit was in the background. It continues when you open Orbit.")
            log("Build: paused, connection lost in background")
            return
        }
        build.transientFailures += 1
        guard build.transientFailures <= maxRetries else {
            build.finishedAt = Date()
            build.state = .failed(BuildStatusText.failure(step: step, error: error))
            log("Build: failed after retries")
            finished(build)
            return
        }
        let delay = backoff(build.transientFailures)
        build.setTransientNotice("No connection, trying again shortly. (\(BuildStatusText.message(for: error)))")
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
        let attempt = build.attempt
        build.task = Task { [weak self] in await self?.runAgent(build, attempt: attempt) }
    }

    private func runAgent(_ build: MiniAppBuild, attempt: Int) async {
        guard let agent else { return failAgent(build, message: "No coding agent is connected.") }
        let name = build.agentName
        let source = AgentBuildPrompt.source(buildID: build.id)
        do {
            if build.agentTask == nil {
                guard let choice = build.agentChoice else { return askForAgent(build) }
                let created = try await launchAgent(build, attempt: attempt) {
                    try await agent.create(build.request, choice: choice, source: source, requestID: build.launchID)
                }
                guard build.attempt == attempt else {
                    agent.end(created, stop: true)
                    return
                }
                build.agentTask = created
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
                        build.setTransientNotice("Can't reach \(name) right now; Orbit keeps checking. (\(BuildStatusText.message(for: error)))")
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
            stopThread(of: build)
            build.agentTask = nil
            if case ExecutorError.agentNotLinked? = error as? ExecutorError {
                return askForAgent(build)
            }
            failAgent(build, message: "\(name) didn't start the build. \(BuildStatusText.message(for: error))")
        }
    }

    private func askForAgent(_ build: MiniAppBuild) {
        build.task = nil
        pauseForAgent(build)
        persist()
        log("Build: waiting for an agent to be chosen")
    }

    private func pauseForAgent(_ build: MiniAppBuild) {
        build.asksForAgent = true
        pause(build, notice: build.agentChoice.map { "\($0.agent.title) (\($0.account.label)) isn’t available in Executor." }
            ?? "Orbit doesn’t know which coding agent this was for.")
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
                build.setTransientNotice("Can't reach \(build.agentName) right now; Orbit keeps trying. (\(BuildStatusText.message(for: error)))")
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

    nonisolated static func awaitsArrival(route: BuildRoute, state: BuildState) -> Bool {
        guard route == .agent else { return false }
        if case .failed = state { return true }
        return state.isActive && !state.isRunning
    }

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
        agent.end(task, stop: false)
    }
}
