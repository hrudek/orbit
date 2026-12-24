import Foundation
import Testing

@Suite("Agent app build requests")
struct AgentBuildRequestTests {
    @Test func thePromptNamesTheSkillTheBuildMarkerAndTheAppToEdit() throws {
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        let build = UUID()
        let source = AgentBuildPrompt.source(buildID: build)
        #expect(source == build.uuidString.lowercased())
        let prompt = AgentBuildPrompt.prompt(instruction: "Make it blue", app: app, slug: "orbit-hello", source: source)
        #expect(prompt.contains("Make it blue"))
        #expect(prompt.contains(#"skills({ app: "orbit", name: "orbit-app" })"#))
        #expect(prompt.contains("`package.build`"))
        #expect(prompt.contains(#""\#(source)""#))
        #expect(prompt.contains("orbit-hello"))
        #expect(prompt.contains("current Executor Git source"))
        #expect(prompt.contains("executor apps deploy"))
        #expect(prompt.contains("tools.executor.appManagement"))
        #expect(prompt.contains("Do not change Orbit itself"))
        #expect(!prompt.contains("tools.orbit.miniapps"))
        let new = AgentBuildPrompt.prompt(instruction: "x", app: nil, source: source)
        #expect(!new.contains("existing Orbit app"))
        #expect(new.contains("Orbit · <Name>"))
    }
}

@MainActor
final class FakeAgent: AgentAppBuilding {
    var agent = CodingAgent.t3Code
    var launched: [MiniAppRequest] = []
    var sources: [String] = []
    var stopped: [String] = []
    var cleanedUp: [String] = []
    var twoSteps = false
    var started: [String] = []
    var startGate: Gate?
    var launchError: (any Error)?
    var launchErrors: [any Error] = []
    var requestIDs: [UUID] = []
    var status = "running"
    var refreshError: (any Error)?
    var refreshes = 0
    var publishes: MiniAppManifest?
    var synced: MiniAppManifest?

    var choice: AgentChoice? { AgentChoice(agent: agent, account: AgentAccount(id: "acc_a", label: "Demo")) }
    var unavailable: Set<CodingAgent> = []

    func create(_ request: MiniAppRequest, choice: AgentChoice, source: String, requestID: UUID) async throws -> AgentTask {
        launched.append(request)
        sources.append(source)
        requestIDs.append(requestID)
        if !launchErrors.isEmpty { throw launchErrors.removeFirst() }
        if let launchError { throw launchError }
        if unavailable.contains(choice.agent) { throw ExecutorError.agentNotLinked(choice.agent) }
        return AgentTask(threadID: "thread-\(launched.count)", title: "t", link: nil, status: twoSteps ? AgentTask.created : "starting",
                         createdAt: .now, agent: choice.agent, accountID: choice.account.id)
    }

    func start(_ task: AgentTask, request: MiniAppRequest, source: String) async throws -> AgentTask {
        guard task.status == AgentTask.created else { return task }
        await startGate?.wait()
        started.append(task.threadID)
        var task = task
        task.status = "running"
        return task
    }

    func refresh(_ task: AgentTask) async throws -> AgentTask {
        refreshes += 1
        if let refreshError { throw refreshError }
        var task = task
        task.status = status
        return task
    }

    func published(source: String) async -> MiniAppManifest? { publishes }

    func arrived(source: String) -> MiniAppManifest? { synced }

    func end(_ task: AgentTask, stop: Bool) {
        if stop { stopped.append(task.threadID) }
        cleanedUp.append(task.threadID)
    }
}

@MainActor
@Suite("Agent builds in the queue")
struct AgentBuildQueueTests {
    final class Finished {
        var builds: [MiniAppBuild] = []
        var saved = 0
    }

    func queue(_ t3: FakeAgent, record: Finished = Finished()) -> BuildQueue {
        let queue = BuildQueue()
        queue.agent = t3
        queue.agentPollInterval = .milliseconds(1)
        queue.finished = { record.builds.append($0) }
        queue.save = { manifest, _, _, _ in
            record.saved += 1
            return manifest
        }
        return queue
    }

    func request(_ text: String) -> MiniAppRequest {
        MiniAppRequest(instruction: text, current: nil, target: .new(existingIDs: []))
    }

    func wait(until condition: () -> Bool) async {
        for _ in 0..<400 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func aSentRequestBuildsWithTheAgentUntilTheAppArrivesThenCleansUp() async throws {
        let t3 = FakeAgent()
        let finished = Finished()
        let queue = queue(t3, record: finished)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        #expect(build.state == .handedOff)
        #expect(build.route == .agent)
        await wait { build.agentTask != nil }
        #expect(t3.launched.map(\.instruction) == ["Build me a card game"])
        #expect(build.agentTask?.status == "running" || build.agentTask?.status == "starting")
        t3.publishes = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(build.title == "Hello")
        #expect(build.manifest?.id == "hello")
        #expect(finished.builds.map(\.id) == [build.id])
        await wait { !t3.cleanedUp.isEmpty }
        #expect(t3.cleanedUp == ["thread-1"])
    }

    @Test func aThreadThatEndsWithoutAnAppFails() async {
        let t3 = FakeAgent()
        t3.status = "idle"
        let queue = queue(t3)
        let build = queue.enqueueAgent(request("a quiz"), original: nil)
        await wait { build.failure != nil }
        #expect(build.failure?.contains("without publishing") == true)
        await wait { !t3.cleanedUp.isEmpty }
        #expect(t3.cleanedUp == ["thread-1"])
    }

    @Test func cancellingStopsTheThread() async {
        let t3 = FakeAgent()
        let queue = queue(t3)
        let build = queue.enqueueAgent(request("a quiz"), original: nil)
        await wait { build.agentTask != nil }
        queue.cancel(build)
        #expect(t3.stopped == ["thread-1"])
        #expect(t3.cleanedUp == ["thread-1"])
    }

    final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        func advance(hours: Double) { now += hours * 3600 }
    }

    func clocked(_ t3: FakeAgent, _ clock: Clock, record: Finished = Finished()) -> BuildQueue {
        let queue = queue(t3, record: record)
        queue.now = { clock.now }
        return queue
    }

    func polls(_ t3: FakeAgent, more: Int) async {
        let target = t3.refreshes + more
        await wait { t3.refreshes >= target }
    }

    @Test func aThreadThatRunsTooLongTimesOutAndALateAppStillFinishesIt() async throws {
        let t3 = FakeAgent()
        let clock = Clock()
        let queue = clocked(t3, clock)
        let build = queue.enqueueAgent(request("a quiz"), original: nil)
        await polls(t3, more: 3)
        #expect(build.state == .handedOff)
        clock.advance(hours: 4)
        await wait { build.failure != nil }
        #expect(build.failure?.hasPrefix("Timed out") == true)
        #expect(t3.stopped.isEmpty)
        let refreshes = t3.refreshes
        try await Task.sleep(for: .milliseconds(20))
        #expect(t3.refreshes == refreshes)

        t3.synced = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        await queue.checkArrivals()
        #expect(build.state == .done)
    }

    @Test func retryingATimedOutBuildWaitsTheFullTimeAgain() async {
        let t3 = FakeAgent()
        let clock = Clock()
        let queue = clocked(t3, clock)
        let build = queue.enqueueAgent(request("a quiz"), original: nil)
        await wait { build.agentTask != nil }
        clock.advance(hours: 5)
        await wait { build.failure != nil }
        queue.retry(build)
        await polls(t3, more: 5)
        #expect(build.state == .handedOff)
    }

    @Test func anArrivedAppFinishesAT3BuildInAnyWaitingState() {
        for state in [BuildState.queued, .paused, .handedOff, .failed("x")] {
            #expect(BuildQueue.awaitsArrival(route: .agent, state: state))
        }
        for state in [BuildState.writing, .adding, .done, .cancelled] {
            #expect(!BuildQueue.awaitsArrival(route: .agent, state: state))
        }
        #expect(!BuildQueue.awaitsArrival(route: .orbit, state: .queued))
    }

    @Test func aFailedLaunchFailsTheBuildAndNeverBuildsInOrbit() async {
        let agent = FakeAgent()
        agent.launchError = ExecutorError.toolFailed("no such tool")
        let queue = queue(agent)
        queue.makeGenerator = { Issue.record("An agent build asked for a generator"); throw CancellationError() }
        let build = queue.enqueueAgent(request("Show my steps"), original: nil)
        await wait { build.failure != nil }
        #expect(build.failure == "T3 Code didn't start the build. \(ExecutorError.toolFailed("no such tool").errorDescription!)")
        #expect(build.route == .agent)
        agent.launchError = nil
        queue.retry(build)
        await wait { build.agentTask != nil }
        #expect(build.route == .agent && build.state == .handedOff)
        queue.cancel(build)
    }

    @Test func aSentRequestGoesToTheAgentWithoutAGenerator() async throws {
        let agent = FakeAgent()
        agent.agent = .openCode
        let queue = queue(agent)
        queue.installedVersion = { OrbitEditBase(deployment: "dep-\($0)", sourceCommit: nil) }
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        let build = queue.enqueueAgent(MiniAppRequest(instruction: "Show my steps", current: app, target: .replace(id: "hello", version: 1)),
                                       original: app)
        #expect(build.state == .handedOff)
        #expect(build.original == app && build.baseVersion?.deployment == "dep-hello")
        await wait { build.agentTask != nil }
        #expect(build.agentName == "OpenCode")
        agent.publishes = app
        await wait { build.state == .done }
        #expect(build.manifest == app)
    }

    @Test func aBuildInOrbitNeverGoesToTheAgent() async {
        let agent = FakeAgent()
        let record = Finished()
        let queue = queue(agent, record: record)
        let generator = MiniAppGenerator(provider: FakeProvider([AIFixtures.manifestJSON]),
                                         prompt: MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"]), maxRepairs: 0)
        let build = queue.enqueue(request("A big card game with an API"), original: nil, generator: generator)
        await wait { build.state == .done }
        #expect(build.route == .orbit && record.saved == 1)
        #expect(agent.launched.isEmpty)
    }

    @Test func anAppOnlyTheAgentCanChangeFailsTheOrbitBuild() async {
        let agent = FakeAgent()
        let queue = queue(agent)
        queue.save = { _, _, _, _ in throw OrbitPublishError.needsT3 }
        let generator = MiniAppGenerator(provider: FakeProvider([AIFixtures.manifestJSON]),
                                         prompt: MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"]), maxRepairs: 0)
        let build = queue.enqueue(request("Make it blue"), original: nil, generator: generator)
        await wait { build.failure != nil }
        #expect(build.failure == "Saving the app failed: \(OrbitPublishError.needsT3.errorDescription!)")
        #expect(agent.launched.isEmpty)
    }

    @Test func withoutAnAgentASentRequestFails() async {
        let queue = BuildQueue()
        let build = queue.enqueueAgent(request("Show my steps"), original: nil)
        await wait { build.failure != nil }
        #expect(build.failure == "No coding agent is connected.")
    }
}
