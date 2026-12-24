import Foundation
import Testing

@Suite("Build routing")
struct BuildRouterTests {
    func route(_ text: String, editing: MiniAppManifest? = nil, builtByAgent: Bool = false, available: Bool = true) -> BuildDecision {
        BuildRouter.decide(instruction: text, editing: editing, editedAppBuiltByAgent: builtByAgent, agentAvailable: available)
    }

    @Test func simpleDisplayAppsStayInOrbitAndTheModelMayHandOff() {
        for text in ["Zeig meine Schritte aus Health", "today's events", "Termine heute als Liste", "Ein Beispiel-Dashboard für Schlaf"] {
            #expect(route(text) == BuildDecision(route: .orbit, reason: .simple, allowsHandOff: true), "\(text)")
        }
    }

    @Test func complexAppsGoToTheAgent() {
        let cases = [
            "Bau mir ein Kartenspiel": "kartenspiel",
            "a quiz about capitals": "quiz",
            "Zeig die Daten aus der Notion API": "api",
            "Lagerverwaltung mit Kategorien": "lagerverwaltung",
            "App mit mehrere Seiten für Rezepte": "mehrere seiten",
            "Snake game": "game",
        ]
        for (text, signal) in cases {
            #expect(route(text) == BuildDecision(route: .agent, reason: .bigRequest(signal)), "\(text)")
        }
        let long = Array(repeating: "word", count: 90).joined(separator: " ")
        #expect(route(long).route == .agent)
    }

    @Test func onlyComplexAppsAreHandedOffAndAskingToBuildHereWins() {
        #expect(route("Zeig meine Schritte, mit T3 Code bauen").route == .orbit)
        #expect(route("Ein Kartenspiel, ohne T3 Code") == BuildDecision(route: .orbit, reason: .override))
        #expect(route("Quiz, T3 Code ignorieren") == BuildDecision(route: .orbit, reason: .override))
        #expect(route("Snake game, selbst bauen") == BuildDecision(route: .orbit, reason: .override))
        #expect(route("Snake game, build it in Orbit") == BuildDecision(route: .orbit, reason: .override))
    }

    @Test func withoutAnAgentEverythingBuildsInOrbit() {
        #expect(route("Bau mir ein Kartenspiel mit T3 Code", available: false) == BuildDecision(route: .orbit, reason: .agentUnavailable))
    }

    @Test func editsGoWhereTheAppWasBuilt() throws {
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        #expect(route("Mach es blau", editing: app, builtByAgent: true) == BuildDecision(route: .agent, reason: .editOfAgentApp))
        #expect(route("Mach es blau", editing: app) == BuildDecision(route: .orbit, reason: .editOfOrbitApp))
        #expect(route("Füg ein Spiel hinzu", editing: app) == BuildDecision(route: .orbit, reason: .editOfOrbitApp))
        #expect(route("Mach es blau, selbst bauen", editing: app, builtByAgent: true) == BuildDecision(route: .orbit, reason: .override))
    }

    @Test func theSheetExplainsTheChoice() {
        #expect(BuildStatusText.explanation(for: BuildDecision(route: .orbit, reason: .simple), agent: .t3Code)
            == "Simple app — built right here in Orbit.")
        #expect(BuildStatusText.explanation(for: BuildDecision(route: .agent, reason: .bigRequest("quiz")), agent: .openCode)
            == "Complex app — OpenCode builds and tests it on your server.")
        #expect(BuildStatusText.pillDetail(for: .handedOff) == "· building")
        #expect(BuildStatusText.pillDetail(for: .done) == "is ready")
    }
}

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
    var isAvailable = true
    var agentApps: Set<String> = []
    var launched: [MiniAppRequest] = []
    var sources: [String] = []
    var stopped: [String] = []
    var stopReasons: [String?] = []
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

    func isBuiltByAgent(_ appID: String) -> Bool { agentApps.contains(appID) }

    func create(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> AgentTask {
        launched.append(request)
        sources.append(source)
        requestIDs.append(requestID)
        if !launchErrors.isEmpty { throw launchErrors.removeFirst() }
        if let launchError { throw launchError }
        return AgentTask(threadID: "thread-\(launched.count)", title: "t", link: nil, status: twoSteps ? AgentTask.created : "starting",
                         createdAt: .now, agent: agent, accountID: "acc_a")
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

    func end(_ task: AgentTask, stop: Bool, reason: String?) {
        if stop {
            stopped.append(task.threadID)
            stopReasons.append(reason)
        }
        cleanedUp.append(task.threadID)
    }
}

@MainActor
@Suite("Agent builds in the queue")
struct AgentBuildQueueTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    final class Finished {
        var builds: [MiniAppBuild] = []
        var saved = 0
    }

    func queue(_ t3: FakeAgent, record: Finished = Finished()) -> BuildQueue {
        let queue = BuildQueue()
        queue.agent = t3
        queue.agentPollInterval = .milliseconds(1)
        queue.finished = { record.builds.append($0) }
        queue.save = { manifest, _, _ in
            record.saved += 1
            return manifest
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

    @Test func aComplexRequestBuildsWithTheAgentUntilTheAppArrivesThenCleansUp() async throws {
        let t3 = FakeAgent()
        let finished = Finished()
        let queue = queue(t3, record: finished)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("Build me a card game"), original: nil, generator: generator(provider), observer: nil)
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
        #expect(provider.conversations.isEmpty)
        await wait { !t3.cleanedUp.isEmpty }
        #expect(t3.cleanedUp == ["thread-1"])
    }

    @Test func aThreadThatEndsWithoutAnAppFails() async {
        let t3 = FakeAgent()
        t3.status = "idle"
        let queue = queue(t3)
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(FakeProvider([])), observer: nil)
        await wait { build.failure != nil }
        #expect(build.failure?.contains("without publishing") == true)
        await wait { !t3.cleanedUp.isEmpty }
        #expect(t3.cleanedUp == ["thread-1"])
    }

    @Test func buildInOrbitInsteadStopsTheThreadAndBuildsOnce() async {
        let t3 = FakeAgent()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.agentTask != nil }
        #expect(queue.canSwitch(build))
        queue.switchRoute(build)
        #expect(build.route == .orbit)
        #expect(build.decision?.reason == .switched)
        #expect(build.agentTask == nil)
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(t3.stopped == ["thread-1"])
        #expect(t3.stopReasons == [AgentBuildPrompt.switchedToOrbitReason])
        #expect(t3.cleanedUp == ["thread-1"])
        #expect(t3.launched.count == 1)
        #expect(record.saved == 1)
        #expect(provider.conversations.count == 1)
        #expect(provider.conversations.first?.request?.allowsHandOff == false)
    }

    @Test func cancellingStopsTheThreadWithoutAReason() async {
        let t3 = FakeAgent()
        let queue = queue(t3)
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(FakeProvider([])), observer: nil)
        await wait { build.agentTask != nil }
        queue.cancel(build)
        #expect(t3.stopped == ["thread-1"])
        #expect(t3.stopReasons == [nil])
        #expect(t3.cleanedUp == ["thread-1"])
    }

    @Test func theInterruptCarriesAReasonOnlyWhenGiven() {
        let plain = T3AppBuildRequest.interruptInput(threadID: "t", accountID: "a", reason: nil)
        #expect(plain["input"] == ["threadId": "t", "stop": true])
        let switched = T3AppBuildRequest.interruptInput(threadID: "t", accountID: "a", reason: "why")
        #expect(switched["input"]?["reason"] == "why")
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
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(FakeProvider([])), observer: nil)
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
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(FakeProvider([])), observer: nil)
        await wait { build.agentTask != nil }
        clock.advance(hours: 5)
        await wait { build.failure != nil }
        queue.retry(build)
        await polls(t3, more: 5)
        #expect(build.state == .handedOff)
    }

    @Test(arguments: [BuildState.queued, .paused])
    func switchingAWaitingT3BuildWhoseAppArrivedFinishesIt(state: BuildState) async throws {
        let t3 = FakeAgent()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.agentTask != nil }
        queue.setState(state, of: build)
        t3.synced = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        queue.switchRoute(build)
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(build.route == .agent)
        #expect(t3.stopped.isEmpty)
        #expect(record.saved == 0)
        #expect(provider.conversations.isEmpty)
    }

    @Test func anArrivedAppFinishesAT3BuildInAnyWaitingState() {
        for state in [BuildState.queued, .paused, .handedOff, .failed("x")] {
            #expect(BuildQueue.awaitsArrival(route: .agent, state: state))
        }
        for state in [BuildState.writing, .adding, .done, .cancelled] {
            #expect(!BuildQueue.awaitsArrival(route: .agent, state: state))
        }
        #expect(!BuildQueue.awaitsArrival(route: .orbit, state: .queued))
        #expect(!BuildQueue.awaitsArrival(route: nil, state: .queued))
    }

    @Test func switchingAfterT3PublishedKeepsItsApp() async throws {
        let t3 = FakeAgent()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.agentTask != nil }
        t3.synced = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        queue.switchRoute(build)
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(build.route == .agent)
        #expect(t3.stopped.isEmpty)
        #expect(record.saved == 0)
        #expect(provider.conversations.isEmpty)
    }

    @Test func anAppT3PublishesDuringTheOrbitBuildIsNotSavedTwice() async throws {
        let t3 = FakeAgent()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.delay = .milliseconds(50)
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.agentTask != nil }
        queue.switchRoute(build)
        #expect(build.route == .orbit)
        var published = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        published.name = "From T3"
        t3.synced = published
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(record.saved == 0)
        #expect(build.manifest?.name == "From T3")
        #expect(build.title == "From T3")
    }

    @Test func anOrbitBuildIsNeverSwitchedToTheAgent() async {
        let t3 = FakeAgent()
        let queue = queue(t3)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let build = queue.enqueue(request("Show my steps"), original: nil, generator: generator(slow), observer: nil)
        #expect(build.route == .orbit)
        #expect(!queue.canSwitch(build))
        queue.switchRoute(build)
        #expect(build.route == .orbit)
        #expect(t3.launched.isEmpty)
        queue.cancel(build)
    }

    @Test func theModelCanHandOff() async {
        let t3 = FakeAgent()
        let queue = queue(t3)
        let provider = FakeProvider([#"{"handOff": {"reason": "Needs several screens."}}"#])
        let build = queue.enqueue(request("A recipe book"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.agentTask != nil }
        #expect(build.route == .agent)
        #expect(build.decision?.reason == .model("Needs several screens."))
        #expect(provider.conversations.first?.request?.allowsHandOff == true)
        #expect(provider.conversations.first?.system.contains("hand_off_to_coding_agent") == true)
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
        #expect(build.state == .handedOff && build.inBackground)
        #expect(build.original == app && build.baseVersion?.deployment == "dep-hello")
        await wait { build.agentTask != nil }
        #expect(build.agentName == "OpenCode")
        agent.publishes = app
        await wait { build.state == .done }
        #expect(build.manifest == app)
    }

    @Test func withoutAnAgentASentRequestFails() async {
        let queue = BuildQueue()
        let build = queue.enqueueAgent(request("Show my steps"), original: nil)
        await wait { build.failure != nil }
        #expect(build.failure == "No coding agent is connected.")
    }

    @Test func editsOfT3AppsGoBackToT3() async throws {
        let t3 = FakeAgent()
        t3.agentApps = ["hello"]
        let queue = queue(t3)
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        let build = queue.enqueue(MiniAppRequest(instruction: "Make it blue", current: app, target: .replace(id: "hello", version: 1)),
                                  original: app, generator: generator(FakeProvider([])), observer: nil)
        #expect(build.route == .agent)
        await wait { !t3.launched.isEmpty }
        #expect(t3.launched.first?.current?.id == "hello")
        queue.cancel(build)
        await wait { !t3.stopped.isEmpty }
        #expect(t3.stopped == ["thread-1"])
    }
}

@Suite("Model hand-off")
struct HandOffTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    @Test func aHandOffReplyIsOnlyReadWhenAllowed() async {
        var request = MiniAppRequest(instruction: "x", current: nil, target: .new(existingIDs: []))
        let reply = #"{"handOff": {"reason": "Too big."}}"#
        let notAllowed = FakeProvider([reply])
        await #expect(throws: AIError.self) {
            _ = try await MiniAppGenerator(provider: notAllowed, prompt: prompt, maxRepairs: 0).generate(request)
        }
        #expect(notAllowed.conversations.first?.system.contains("hand_off_to_coding_agent") == false)
        request.allowsHandOff = true
        await #expect(throws: HandOffToAgent(reason: "Too big.")) {
            _ = try await MiniAppGenerator(provider: FakeProvider([reply]), prompt: prompt, maxRepairs: 0).generate(request)
        }
    }

    @Test func anthropicOffersTheHandOffToolOnlyWhenAllowed() throws {
        let provider = AnthropicProvider(apiKey: "k", model: "m", schema: ["type": "object"])
        var request = MiniAppRequest(instruction: "x", current: nil, target: .new(existingIDs: []))
        request.allowsHandOff = true
        let body = provider.body(for: AIConversation(system: "s", turns: [.user("u")], request: request))
        #expect(body["tools"]?.array?.compactMap { $0["name"]?.string } == ["save_miniapp", "report_missing_data", "hand_off_to_coding_agent"])
        let response: JSONValue = ["stop_reason": "tool_use", "content": [
            ["type": "tool_use", "id": "toolu_3", "name": "hand_off_to_coding_agent", "input": ["reason": "Several screens."]],
        ]]
        let reply = try AnthropicProvider.reply(from: response.encoded())
        #expect(ManifestExtractor.handOff(from: reply.text) == HandOffToAgent(reason: "Several screens."))
    }
}

@MainActor
@Suite("Composer with a coding agent")
struct AgentComposerTests {
    @Test func anEditOfAnAgentAppLeavesTheSheetAtOnce() async throws {
        let t3 = FakeAgent()
        t3.agentApps = ["hello"]
        let queue = BuildQueue()
        queue.agent = t3
        queue.agentPollInterval = .milliseconds(1)
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])
        let composer = MiniAppComposer(original: app, existingIDs: ["hello"], queue: queue) {
            MiniAppGenerator(provider: FakeProvider([]), prompt: prompt)
        }
        composer.instruction = "Make it blue"
        composer.submit()
        #expect(composer.phase == .handedOff)
        #expect(composer.build == nil)
        #expect(queue.background.first?.route == .agent)
        #expect(composer.continueInBackground())
        queue.cancel(queue.builds[0])
    }
}
