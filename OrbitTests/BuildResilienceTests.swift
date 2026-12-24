import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@Suite("Transient build errors")
struct TransientFailureTests {
    @Test func networkDropsTimeoutsAndServerErrorsAreTransient() {
        for error: any Error in [
            URLError(.networkConnectionLost), URLError(.timedOut), URLError(.notConnectedToInternet),
            ExecutorError.network("lost"), ExecutorError.server(502), ExecutorError.server(429),
            ExecutorError.toolFailed("Tool call timed out after 60s"), ExecutorError.toolFailed("Service temporarily unavailable"),
            ExecutorError.toolFailed("Upstream answered 503"),
            ExecutorError.failed(ExecutorFailure(status: 503, code: "ServiceUnavailable", message: "Try again")),
            ExecutorError.failed(ExecutorFailure(status: 400, code: "Busy", message: "x", retryable: true)),
            ExecutorError.failed(ExecutorFailure(status: 502, code: "ToolCallFailed", message: "Tool call timed out")),
            AIError.network("x"), AIError.server(.anthropic, 500), AIError.overloaded(.anthropic),
            NSError(domain: NSPOSIXErrorDomain, code: 53),
        ] {
            #expect(TransientFailure.isTransient(error), "\(error)")
        }
    }

    @Test func realFailuresAreNot() {
        for error: any Error in [
            URLError(.badURL), ExecutorError.unauthorized, ExecutorError.server(404), ExecutorError.toolFailed("No such thread"),
            ExecutorError.toolFailed("AppNameTaken: an app named Orbit · Water exists."),
            ExecutorError.failed(ExecutorFailure(status: 502, code: "ToolCallFailed", message: "Invalid mini-app manifest")),
            ExecutorError.failed(ExecutorFailure(status: 409, code: "SourceError", message: "The app's source changed.")),
            ExecutorError.notConnected, AIError.unauthorized(.anthropic), AIError.invalidOutput(["x"]), CancellationError(),
        ] {
            #expect(!TransientFailure.isTransient(error), "\(error)")
        }
    }

    @Test func backoffGrowsAndStops() {
        #expect(TransientFailure.backoff(after: 1) == .seconds(5))
        #expect(TransientFailure.backoff(after: 2) == .seconds(10))
        #expect(TransientFailure.backoff(after: 20) == .seconds(120))
    }

    @Test func threadStatuses() {
        #expect(BuildQueue.threadOutcome("running") == .running)
        #expect(BuildQueue.threadOutcome("something-new") == .running)
        #expect(BuildQueue.threadOutcome("failed") == .failed)
        #expect(BuildQueue.threadOutcome("error") == .failed)
        #expect(BuildQueue.threadOutcome("idle") == .ended)
    }
}

final class MemoryBuildStore: BuildStoring {
    var records: [BuildRecord] = []
    func load() -> [BuildRecord] { records }
    func save(_ records: [BuildRecord]) { self.records = records }
}

@MainActor
@Suite("Builds that survive the background")
struct BuildResilienceTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    final class Recorder {
        var finished: [MiniAppBuild] = []
        var saved = 0
        var expire: (@MainActor () -> Void)?
        var ended: [Bool] = []
        var active = false
    }

    func queue(_ t3: FakeAgent? = nil, store: MemoryBuildStore = MemoryBuildStore(), recorder: Recorder = Recorder(),
               active: Bool = true) -> BuildQueue {
        let queue = BuildQueue()
        queue.agent = t3
        queue.agentPollInterval = .milliseconds(1)
        queue.backoff = { _ in .milliseconds(2) }
        queue.store = store
        queue.isAppActive = { active }
        queue.finished = { recorder.finished.append($0) }
        queue.save = { manifest, _, _, _ in
            recorder.saved += 1
            return manifest
        }
        queue.beginBackgroundWork = { _, expired in
            recorder.expire = expired
            return BuildBackgroundWork(end: { recorder.ended.append($0) })
        }
        return queue
    }

    func generator(_ provider: FakeProvider) -> MiniAppGenerator {
        MiniAppGenerator(provider: provider, prompt: prompt, maxRepairs: 0)
    }

    func request(_ text: String) -> MiniAppRequest {
        MiniAppRequest(instruction: text, current: nil, target: .new(existingIDs: []))
    }

    func wait(until condition: () -> Bool) async {
        for _ in 0..<400 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func app() throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
    }

    @Test func t3ChecksThatCannotReachT3KeepWaiting() async throws {
        let t3 = FakeAgent()
        t3.refreshError = ExecutorError.network("The network connection was lost.")
        let queue = queue(t3)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { t3.refreshes >= 5 }
        #expect(build.state == .handedOff)
        #expect(build.notice?.contains("Can't reach T3 Code") == true)
        t3.refreshError = ExecutorError.toolFailed("Executor call timed out")
        await wait { t3.refreshes >= 10 }
        #expect(build.state == .handedOff)
        t3.refreshError = nil
        t3.publishes = try app()
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(build.notice == nil)
    }

    @Test func t3FailsOnlyWhenTheThreadFails() async {
        let t3 = FakeAgent()
        t3.status = "failed"
        let queue = queue(t3)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { build.failure != nil }
        #expect(build.failure?.contains("reported the thread as failed") == true)
    }

    @Test func aDroppedLaunchIsSentAgainWithTheSameRequestID() async {
        let t3 = FakeAgent()
        t3.launchErrors = [URLError(.networkConnectionLost), ExecutorError.server(503)]
        let queue = queue(t3)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { build.agentTask != nil }
        #expect(build.route == .agent)
        #expect(t3.launched.count == 3)
        #expect(Set(t3.requestIDs) == [build.id])
        queue.cancel(build)
    }

    @Test func aRunningT3BuildIsSavedAndResumedAfterARelaunch() async throws {
        let t3 = FakeAgent()
        let store = MemoryBuildStore()
        let first = queue(t3, store: store)
        let build = first.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { store.records.first?.agentTask != nil }
        let record = try #require(store.records.first)
        #expect(record.id == build.id)
        #expect(record.route == .agent)
        #expect(record.agentTask?.threadID == "thread-1")
        first.cancel(build)
        store.records = [record]

        let relaunched = FakeAgent()
        let recorder = Recorder()
        let second = queue(relaunched, store: store, recorder: recorder)
        second.restore()
        let restored = try #require(second.builds.first)
        #expect(restored.id == build.id)
        #expect(restored.state == .handedOff)
        #expect(restored.route == .agent)
        relaunched.publishes = try app()
        await wait { restored.state == .done }
        #expect(restored.state == .done)
        #expect(relaunched.launched.isEmpty)
        #expect(recorder.finished.map(\.id) == [build.id])
        #expect(store.records.isEmpty)
    }

    @Test func aRestoredAgentBuildThatCannotStartFails() async throws {
        let agent = FakeAgent()
        agent.launchError = ExecutorError.notConnected
        let store = MemoryBuildStore()
        store.records = [BuildRecord(id: UUID(), instruction: "A greeting", original: nil, title: "A greeting", route: .agent,
                                     agentTask: nil, startedAt: .now, agentChoice: agent.choice)]
        let queue = queue(agent, store: store)
        queue.makeGenerator = { generator(FakeProvider([AIFixtures.manifestJSON])) }
        queue.restore()
        let build = try #require(queue.builds.first)
        await wait { build.failure != nil }
        #expect(build.failure?.hasPrefix("T3 Code didn't start the build.") == true)
        #expect(build.route == .agent)
    }

    @Test func aManualRetryLaunchesWithANewID() async {
        let agent = FakeAgent()
        agent.status = "failed"
        let store = MemoryBuildStore()
        let queue = queue(agent, store: store)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { build.failure != nil }
        agent.status = "running"
        queue.retry(build)
        await wait { agent.requestIDs.count == 2 }
        #expect(agent.requestIDs.first == build.id)
        #expect(agent.requestIDs.last != build.id)
        #expect(store.records.first?.launchID == agent.requestIDs.last)
        queue.cancel(build)
    }

    @Test func aSessionIsSavedBeforeItsPromptAndARestartOnlyPromptsIt() async throws {
        let agent = FakeAgent()
        agent.twoSteps = true
        let gate = Gate()
        agent.startGate = gate
        let store = MemoryBuildStore()
        let first = queue(agent, store: store)
        let build = first.enqueueAgent(request("Build me a card game"), original: nil)
        #expect(store.records.map(\.id) == [build.id])
        await wait { store.records.first?.agentTask != nil }
        let record = try #require(store.records.first)
        #expect(record.agentTask?.status == AgentTask.created)
        #expect(record.agentTask?.accountID == "acc_a")

        let relaunched = FakeAgent()
        relaunched.twoSteps = true
        let second = queue(relaunched, store: MemoryBuildStore())
        second.store?.save([record])
        second.restore()
        await wait { relaunched.started == ["thread-1"] }
        #expect(relaunched.launched.isEmpty)
        #expect(relaunched.started == ["thread-1"])
        second.cancel(second.builds[0])
        first.cancel(build)
        await gate.open()
    }

    @Test func aBuildSavedBeforeOpenCodeStillLoads() throws {
        let saved = #"{"id":"6F2C2B8E-8A70-4C47-9B54-5D2C1C0E3A11","instruction":"quiz","title":"quiz","route":"t3","startedAt":0,"t3Task":{"threadID":"th-1","title":"t","status":"running","createdAt":0}}"#
        let record = try JSONDecoder().decode(BuildRecord.self, from: Data(saved.utf8))
        #expect(record.route == .agent)
        #expect(record.agentTask?.codingAgent == .t3Code)
        #expect(record.agentChoice == nil)
        #expect(String(decoding: try JSONEncoder().encode(record), as: UTF8.self).contains(#""t3Task""#))
    }

    @Test func anAppArrivingThroughSyncFinishesTheBuildEvenAfterItFailed() async throws {
        let t3 = FakeAgent()
        t3.status = "failed"
        let recorder = Recorder()
        let queue = queue(t3, recorder: recorder)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { build.failure != nil }
        t3.synced = try app()
        await queue.checkArrivals()
        #expect(build.state == .done)
        #expect(build.manifest?.id == "hello")
        #expect(recorder.finished.last?.id == build.id)
    }

    @Test func anAppArrivingThroughSyncFinishesARunningBuild() async throws {
        let t3 = FakeAgent()
        t3.refreshError = URLError(.timedOut)
        let queue = queue(t3)
        queue.agentPollInterval = .seconds(60)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { build.agentTask != nil }
        t3.synced = try app()
        await queue.checkArrivals()
        #expect(build.state == .done)
        #expect(build.title == "Hello")
    }

    @Test func aDroppedConnectionInTheBackgroundPausesAndResumesWhenActive() async {
        let recorder = Recorder()
        let store = MemoryBuildStore()
        let queue = queue(store: store, recorder: recorder)
        queue.isAppActive = { recorder.active }
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.errors = [URLError(.networkConnectionLost)]
        let build = queue.enqueue(request("A greeting"), original: nil, generator: generator(provider))
        await wait { build.state == .paused }
        #expect(build.state == .paused)
        #expect(build.failure == nil)
        #expect(recorder.ended == [false])
        #expect(store.records.map(\.id) == [build.id])
        recorder.active = true
        queue.becameActive()
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(recorder.saved == 1)
        #expect(store.records.isEmpty)
    }

    @Test func onScreenADroppedConnectionIsRetried() async {
        let recorder = Recorder()
        let queue = queue(recorder: recorder)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.errors = [AIError.network("lost"), URLError(.timedOut)]
        let build = queue.enqueue(request("A greeting"), original: nil, generator: generator(provider))
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(provider.conversations.count == 3)
    }

    @Test func retriesRunOutWithASpecificMessage() async {
        let queue = queue()
        queue.maxRetries = 1
        let provider = FakeProvider([])
        provider.errors = [AIError.network("lost"), AIError.network("lost again")]
        let build = queue.enqueue(request("A greeting"), original: nil, generator: generator(provider))
        await wait { build.failure != nil }
        #expect(build.failure?.hasPrefix("Writing the app failed:") == true)
    }

    @Test func expiredBackgroundTimePausesTheBuild() async {
        let recorder = Recorder()
        let queue = queue(recorder: recorder)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let build = queue.enqueue(request("A greeting"), original: nil, generator: generator(slow))
        #expect(build.state == .writing)
        await wait { recorder.expire != nil }
        recorder.expire?()
        #expect(build.state == .paused)
        #expect(build.notice?.contains("iOS paused") == true)
        await wait { !recorder.ended.isEmpty }
        #expect(recorder.ended == [false])
        queue.cancel(build)
    }

    @Test func aRestoredOrbitBuildWaitsPausedAndMakesItsGenerator() async throws {
        let store = MemoryBuildStore()
        store.records = [BuildRecord(id: UUID(), instruction: "A greeting", original: nil, title: "A greeting", route: .orbit,
                                     agentTask: nil, startedAt: .now)]
        let queue = queue(store: store)
        queue.makeGenerator = { generator(FakeProvider([AIFixtures.manifestJSON])) }
        queue.restore()
        let build = try #require(queue.builds.first)
        #expect(build.state == .paused)
        queue.becameActive()
        await wait { build.state == .done }
        #expect(build.state == .done)
    }

    @Test func theFileStoreRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("builds-\(UUID().uuidString).json")
        let store = BuildFileStore(url: url)
        let record = BuildRecord(id: UUID(), instruction: "x", original: try app(), title: "Hello", route: .agent,
                                 agentTask: AgentTask(threadID: "t", title: "t", link: nil, status: "running", createdAt: .now),
                                 startedAt: Date(timeIntervalSince1970: 1_000))
        store.save([record])
        #expect(store.load() == [record])
        store.save([])
        #expect(store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aRetryGoesToTheAgentAndAccountChosenAtFirst() async throws {
        let agent = FakeAgent()
        agent.launchError = ExecutorError.notConnected
        let queue = queue(agent)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        let choice = build.agentChoice
        await queue.task(of: build)?.value
        #expect(build.failure != nil)
        agent.launchError = nil
        agent.agent = .openCode
        queue.retry(build)
        await wait { build.agentTask != nil }
        #expect(build.agentChoice == choice)
        #expect(build.agentTask?.choice?.agent == .t3Code)
        queue.cancel(build)
    }

    @Test func aRestartKeepsTheChosenAgentBeforeItsThreadExists() async throws {
        let store = MemoryBuildStore()
        let first = queue(FakeAgent(), store: store)
        let build = first.enqueueAgent(request("Build me a card game"), original: nil)
        let saved = try JSONEncoder().encode(store.records)
        first.cancel(build)
        store.records = try JSONDecoder().decode([BuildRecord].self, from: saved)
        let agent = FakeAgent()
        agent.agent = .openCode
        let second = queue(agent, store: store)
        second.restore()
        let restored = try #require(second.builds.first)
        await wait { restored.agentTask != nil }
        #expect(restored.agentTask?.agent == .t3Code)
        second.cancel(restored)
    }

    @Test func anUnavailableAgentPausesTheBuildUntilAnotherIsChosen() async throws {
        let agent = FakeAgent()
        agent.unavailable = [.t3Code]
        let queue = queue(agent)
        let build = queue.enqueueAgent(request("Build me a card game"), original: nil)
        await wait { build.asksForAgent }
        #expect(build.state == .paused && build.agentTask == nil)
        agent.agent = .openCode
        queue.becameActive()
        #expect(build.state == .paused && agent.launched.count == 1)
        queue.send(build, to: try #require(agent.choice))
        await wait { build.agentTask != nil }
        #expect(build.agentTask?.agent == .openCode && !build.asksForAgent)
        #expect(agent.requestIDs[0] != agent.requestIDs[1])
        queue.cancel(build)
    }

    @Test func aSavedBuildWithoutAnAgentAsksForOne() async throws {
        let agent = FakeAgent()
        let store = MemoryBuildStore()
        store.records = [BuildRecord(id: UUID(), instruction: "quiz", title: "quiz", route: .agent, startedAt: .now)]
        let queue = queue(agent, store: store)
        queue.restore()
        await wait { queue.builds[0].asksForAgent }
        #expect(queue.builds[0].asksForAgent && agent.launched.isEmpty)
    }

    @Test func aRunningBuildSavedWithoutAnAccountIsFollowedAfterARelaunch() async throws {
        let id = UUID()
        let saved = #"[{"id":"\#(id.uuidString)","instruction":"quiz","title":"quiz","route":"t3","startedAt":0,"t3Task":{"threadID":"th-1","title":"t","status":"running","createdAt":0}}]"#
        let agent = FakeAgent()
        agent.agent = .openCode
        let store = MemoryBuildStore()
        store.records = try JSONDecoder().decode([BuildRecord].self, from: Data(saved.utf8))
        let queue = queue(agent, store: store)
        queue.restore()
        let build = try #require(queue.builds.first)
        await wait { agent.refreshes > 0 || build.asksForAgent }
        #expect(build.state == .handedOff && !build.asksForAgent && build.agentName == "T3 Code")
        #expect(agent.launched.isEmpty && agent.stopped.isEmpty)
        agent.publishes = try app()
        await wait { build.state == .done }
        #expect(build.state == .done && agent.launched.isEmpty && agent.cleanedUp == ["th-1"])
    }

    @Test(arguments: [true, false])
    func aBuildThatAsksForAnAgentStillAsksAfterARelaunch(knowsAgent: Bool) async throws {
        let store = MemoryBuildStore()
        let gone = FakeAgent()
        gone.unavailable = [.t3Code]
        store.records = [BuildRecord(id: UUID(), instruction: "quiz", title: "quiz", route: .agent, startedAt: .now,
                                     agentChoice: knowsAgent ? gone.choice : nil)]
        let first = queue(gone, store: store)
        first.restore()
        await wait { first.builds[0].asksForAgent }
        store.records = try JSONDecoder().decode([BuildRecord].self, from: try JSONEncoder().encode(store.records))

        let agent = FakeAgent()
        let second = queue(agent, store: store)
        second.restore()
        second.becameActive()
        let build = try #require(second.builds.first)
        await wait { !agent.launched.isEmpty || build.asksForAgent }
        try await Task.sleep(for: .milliseconds(50))
        #expect(build.id == first.builds[0].id && build.state == .paused && build.asksForAgent)
        #expect(build.notice == first.builds[0].notice && build.notice != nil)
        #expect(agent.launched.isEmpty && store.records.map(\.id) == [build.id])
        second.send(build, to: try #require(agent.choice))
        await wait { build.agentTask != nil }
        #expect(agent.launched.count == 1 && !build.asksForAgent)
        second.cancel(build)
    }
}
