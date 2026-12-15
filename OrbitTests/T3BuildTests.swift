import Foundation
import Testing

@Suite("Build routing")
struct BuildRouterTests {
    func route(_ text: String, editing: MiniAppManifest? = nil, builtByT3: Bool = false, available: Bool = true) -> BuildDecision {
        BuildRouter.decide(instruction: text, editing: editing, editedAppBuiltByT3: builtByT3, t3Available: available)
    }

    @Test func simpleDisplayAppsStayInOrbitAndTheModelMayHandOff() {
        for text in ["Zeig meine Schritte aus Health", "today's events", "Termine heute als Liste", "Ein Beispiel-Dashboard für Schlaf"] {
            #expect(route(text) == BuildDecision(route: .orbit, reason: .simple, allowsHandOff: true), "\(text)")
        }
    }

    @Test func biggerAppsGoToT3() {
        let cases = [
            "Bau mir ein Kartenspiel": "kartenspiel",
            "a quiz about capitals": "quiz",
            "Zeig die Daten aus der Notion API": "api",
            "Lagerverwaltung mit Kategorien": "lagerverwaltung",
            "App mit mehrere Seiten für Rezepte": "mehrere seiten",
            "Snake game": "game",
        ]
        for (text, signal) in cases {
            #expect(route(text) == BuildDecision(route: .t3, reason: .bigRequest(signal)), "\(text)")
        }
        let long = Array(repeating: "wort", count: 90).joined(separator: " ")
        #expect(route(long).route == .t3)
    }

    @Test func phrasesInThePromptWin() {
        #expect(route("Zeig meine Schritte, mit T3 Code bauen") == BuildDecision(route: .t3, reason: .override))
        #expect(route("Schritte-App an T3 Code übergeben") == BuildDecision(route: .t3, reason: .override))
        #expect(route("Ein Kartenspiel, ohne T3 Code") == BuildDecision(route: .orbit, reason: .override))
        #expect(route("Quiz, T3 Code ignorieren") == BuildDecision(route: .orbit, reason: .override))
        #expect(route("Snake game, selbst bauen") == BuildDecision(route: .orbit, reason: .override))
        #expect(route("Snake game, build it in Orbit") == BuildDecision(route: .orbit, reason: .override))
    }

    @Test func withoutT3EverythingBuildsInOrbit() {
        #expect(route("Bau mir ein Kartenspiel mit T3 Code", available: false) == BuildDecision(route: .orbit, reason: .t3Unavailable))
    }

    @Test func editsGoWhereTheAppWasBuilt() throws {
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        #expect(route("Mach es blau", editing: app, builtByT3: true) == BuildDecision(route: .t3, reason: .editOfT3App))
        #expect(route("Mach es blau", editing: app) == BuildDecision(route: .orbit, reason: .editOfOrbitApp))
        #expect(route("Füg ein Spiel hinzu", editing: app) == BuildDecision(route: .orbit, reason: .editOfOrbitApp))
        #expect(route("Mach es blau, mit T3 Code", editing: app) == BuildDecision(route: .t3, reason: .override))
        #expect(route("Mach es blau, selbst bauen", editing: app, builtByT3: true) == BuildDecision(route: .orbit, reason: .override))
    }

    @Test func theSheetExplainsTheChoice() {
        #expect(BuildStatusText.explanation(for: BuildDecision(route: .orbit, reason: .simple)) == "Simple app — built right here in Orbit.")
        #expect(BuildStatusText.explanation(for: BuildDecision(route: .t3, reason: .bigRequest("quiz")))
            == "Bigger app — T3 Code builds and tests it on your server.")
        #expect(BuildStatusText.pillDetail(for: .handedOff) == "· building")
        #expect(BuildStatusText.pillDetail(for: .done) == "is ready")
    }
}

@Suite("T3 Code app build requests")
struct T3AppBuildRequestTests {
    func project(_ id: String, _ title: String, model: JSONValue = .null) -> JSONValue {
        ["id": .string(id), "title": .string(title), "defaultModelSelection": model, "deletedAt": .null]
    }

    func listResult(_ projects: [JSONValue]) -> JSONValue {
        ["content": [], "structuredContent": ["projects": .array(projects), "nextCursor": .null]]
    }

    @Test func anExistingProjectIsUsedWithItsModel() throws {
        let opus: JSONValue = ["instanceId": "claudeAgent", "model": "claude-opus-5-5"]
        let found = try T3AppBuildRequest.workspace(fromList: listResult([
            project("p1", "Orbit", model: opus), project("p2", "Orbit Apps"),
        ]))
        #expect(found.existing == T3Workspace(projectID: "p2", modelSelection: opus))
        let none = try T3AppBuildRequest.workspace(fromList: listResult([project("p1", "Orbit", model: opus)]))
        #expect(none.existing == nil)
        #expect(none.model == opus)
    }

    @Test func aNewProjectGetsTheTitleAndABorrowedModel() throws {
        let opus: JSONValue = ["instanceId": "claudeAgent", "model": "claude-opus-5-5"]
        #expect(T3AppBuildRequest.createInput(accountID: "acc_1")["input"] == ["title": "Orbit Apps"])
        #expect(T3AppBuildRequest.updateModelInput(projectID: "p9", model: opus, accountID: "acc_1")["input"]?["defaultModelSelection"] == opus)
        let created = try T3AppBuildRequest.workspace(fromCreate: ["structuredContent": ["id": "p9", "defaultModelSelection": .null]], model: opus)
        #expect(created == T3Workspace(projectID: "p9", modelSelection: opus))
    }

    @Test func launchPassesTheModelAndRunsInTheRoot() {
        let opus: JSONValue = ["instanceId": "claudeAgent", "model": "claude-opus-5-5"]
        let id = UUID()
        let project = T3AppBuildRequest.launchInput(workspace: T3Workspace(projectID: "p2", modelSelection: opus), title: "t",
                                                    message: "m", accountID: "acc_1", clientRequestID: id)["input"]
        #expect(project?["projectId"] == "p2")
        #expect(project?["workspaceStrategy"] == ["type": "root"])
        #expect(project?["modelSelection"] == opus)
        #expect(project?["scratch"] == nil)
        let scratch = T3AppBuildRequest.launchInput(workspace: T3Workspace(projectID: nil, modelSelection: opus), title: "t",
                                                    message: "m", accountID: "acc_1", clientRequestID: id)["input"]
        #expect(scratch?["scratch"] == true)
        #expect(scratch?["projectId"] == nil)
    }

    @Test func thePromptNamesTheSkillTheBuildMarkerAndTheAppToEdit() throws {
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        let build = UUID()
        let source = T3AppBuildRequest.source(buildID: build)
        #expect(source == build.uuidString.lowercased())
        let prompt = T3AppBuildRequest.prompt(instruction: "Mach es blau", app: app, slug: "orbit-hallo", source: source)
        #expect(prompt.contains("Mach es blau"))
        #expect(prompt.contains(#"skills({ app: "orbit", name: "orbit-app" })"#))
        #expect(prompt.contains("`package.build`"))
        #expect(prompt.contains(#""\#(source)""#))
        #expect(prompt.contains("orbit-hallo"))
        #expect(prompt.contains("current Executor Git source"))
        #expect(prompt.contains("executor apps deploy"))
        #expect(prompt.contains("tools.executor.appManagement"))
        #expect(prompt.contains("Do not change Orbit itself"))
        #expect(!prompt.contains("tools.orbit.miniapps"))
        let new = T3AppBuildRequest.prompt(instruction: "x", app: nil, source: source)
        #expect(!new.contains("existing Orbit app"))
        #expect(new.contains("Orbit · <Name>"))
    }
}

@MainActor
final class FakeT3: T3AppBuilding {
    var isAvailable = true
    var t3Apps: Set<String> = []
    var launched: [MiniAppRequest] = []
    var sources: [String] = []
    var stopped: [String] = []
    var stopReasons: [String?] = []
    var launchError: (any Error)?
    /// Thrown by the next launches, one each.
    var launchErrors: [any Error] = []
    var requestIDs: [UUID] = []
    var status = "running"
    var refreshError: (any Error)?
    var refreshes = 0
    var publishes: MiniAppManifest?
    /// What an earlier sync brought, without syncing.
    var synced: MiniAppManifest?

    func isBuiltByT3(_ appID: String) -> Bool { t3Apps.contains(appID) }

    func launch(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> (task: T3Task, notice: String?) {
        launched.append(request)
        sources.append(source)
        requestIDs.append(requestID)
        if !launchErrors.isEmpty { throw launchErrors.removeFirst() }
        if let launchError { throw launchError }
        return (T3Task(threadID: "thread-\(launched.count)", title: "t", link: nil, status: "starting", createdAt: .now), nil)
    }

    func refresh(_ task: T3Task) async throws -> T3Task {
        refreshes += 1
        if let refreshError { throw refreshError }
        var task = task
        task.status = status
        return task
    }

    func published(source: String) async -> MiniAppManifest? { publishes }

    func arrived(source: String) -> MiniAppManifest? { synced }

    func stop(_ task: T3Task, reason: String?) async {
        stopped.append(task.threadID)
        stopReasons.append(reason)
    }
}

@MainActor
@Suite("T3 Code builds in the queue")
struct T3BuildQueueTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    final class Finished {
        var builds: [MiniAppBuild] = []
        var saved = 0
    }

    func queue(_ t3: FakeT3, record: Finished = Finished()) -> BuildQueue {
        let queue = BuildQueue()
        queue.t3 = t3
        queue.t3PollInterval = .milliseconds(1)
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

    @Test func aBigRequestBuildsWithT3UntilTheAppArrives() async throws {
        let t3 = FakeT3()
        let finished = Finished()
        let queue = queue(t3, record: finished)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("Bau mir ein Kartenspiel"), original: nil, generator: generator(provider), observer: nil)
        #expect(build.state == .handedOff)
        #expect(build.route == .t3)
        await wait { build.t3Task != nil }
        #expect(t3.launched.map(\.instruction) == ["Bau mir ein Kartenspiel"])
        #expect(build.t3Task?.status == "running" || build.t3Task?.status == "starting")
        t3.publishes = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(build.title == "Hallo")
        #expect(build.manifest?.id == "hello")
        #expect(finished.builds.map(\.id) == [build.id])
        #expect(provider.conversations.isEmpty)
    }

    @Test func aThreadThatEndsWithoutAnAppFails() async {
        let t3 = FakeT3()
        t3.status = "idle"
        let queue = queue(t3)
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(FakeProvider([])), observer: nil)
        await wait { build.failure != nil }
        #expect(build.failure?.contains("without publishing") == true)
    }

    @Test func buildInOrbitInsteadStopsTheThreadAndBuildsOnce() async {
        let t3 = FakeT3()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.t3Task != nil }
        #expect(queue.canSwitch(build))
        queue.switchRoute(build)
        #expect(build.route == .orbit)
        #expect(build.decision?.reason == .switched)
        #expect(build.t3Task == nil)
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(t3.stopped == ["thread-1"])
        #expect(t3.stopReasons == [T3AppBuildRequest.switchedToOrbitReason])
        #expect(t3.launched.count == 1)
        #expect(record.saved == 1)
        #expect(provider.conversations.count == 1)
        // The in-app build cannot hand it back by itself.
        #expect(provider.conversations.first?.request?.allowsHandOff == false)
    }

    @Test func cancellingStopsTheThreadWithoutAReason() async {
        let t3 = FakeT3()
        let queue = queue(t3)
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(FakeProvider([])), observer: nil)
        await wait { build.t3Task != nil }
        queue.cancel(build)
        await wait { !t3.stopped.isEmpty }
        #expect(t3.stopped == ["thread-1"])
        #expect(t3.stopReasons == [nil])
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

    func clocked(_ t3: FakeT3, _ clock: Clock, record: Finished = Finished()) -> BuildQueue {
        let queue = queue(t3, record: record)
        queue.now = { clock.now }
        return queue
    }

    func polls(_ t3: FakeT3, more: Int) async {
        let target = t3.refreshes + more
        await wait { t3.refreshes >= target }
    }

    @Test func aThreadThatRunsTooLongTimesOutAndALateAppStillFinishesIt() async throws {
        let t3 = FakeT3()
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
        let t3 = FakeT3()
        let clock = Clock()
        let queue = clocked(t3, clock)
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(FakeProvider([])), observer: nil)
        await wait { build.t3Task != nil }
        clock.advance(hours: 5)
        await wait { build.failure != nil }
        queue.retry(build)
        await polls(t3, more: 5)
        #expect(build.state == .handedOff)
    }

    @Test func anOldOrbitBuildSwitchedToT3DoesNotTimeOutAtOnce() async {
        let t3 = FakeT3()
        let clock = Clock()
        let queue = clocked(t3, clock)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let build = queue.enqueue(request("Zeig meine Schritte"), original: nil, generator: generator(slow), observer: nil)
        #expect(build.route == .orbit)
        clock.advance(hours: 5)
        queue.switchRoute(build)
        await polls(t3, more: 5)
        #expect(build.route == .t3)
        #expect(build.state == .handedOff)
    }

    @Test(arguments: [BuildState.queued, .paused])
    func switchingAWaitingT3BuildWhoseAppArrivedFinishesIt(state: BuildState) async throws {
        let t3 = FakeT3()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.t3Task != nil }
        queue.setState(state, of: build)
        t3.synced = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        queue.switchRoute(build)
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(build.route == .t3)
        #expect(t3.stopped.isEmpty)
        #expect(record.saved == 0)
        #expect(provider.conversations.isEmpty)
    }

    @Test func anArrivedAppFinishesAT3BuildInAnyWaitingState() {
        for state in [BuildState.queued, .paused, .handedOff, .failed("x")] {
            #expect(BuildQueue.awaitsArrival(route: .t3, state: state))
        }
        for state in [BuildState.writing, .adding, .done, .cancelled] {
            #expect(!BuildQueue.awaitsArrival(route: .t3, state: state))
        }
        #expect(!BuildQueue.awaitsArrival(route: .orbit, state: .queued))
        #expect(!BuildQueue.awaitsArrival(route: nil, state: .queued))
    }

    @Test func switchingAfterT3PublishedKeepsItsApp() async throws {
        let t3 = FakeT3()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.t3Task != nil }
        t3.synced = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        queue.switchRoute(build)
        await wait { build.state == .done }
        #expect(build.state == .done)
        #expect(build.route == .t3)
        #expect(t3.stopped.isEmpty)
        #expect(record.saved == 0)
        #expect(provider.conversations.isEmpty)
    }

    @Test func anAppT3PublishesDuringTheOrbitBuildIsNotSavedTwice() async throws {
        let t3 = FakeT3()
        let record = Finished()
        let queue = queue(t3, record: record)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.delay = .milliseconds(50)
        let build = queue.enqueue(request("a quiz"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.t3Task != nil }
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

    @Test func buildWithT3InsteadCancelsTheGeneration() async {
        let t3 = FakeT3()
        let record = Finished()
        let queue = queue(t3, record: record)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let build = queue.enqueue(request("Zeig meine Schritte"), original: nil, generator: generator(slow), observer: nil)
        #expect(build.route == .orbit)
        #expect(build.state == .writing)
        queue.switchRoute(build)
        #expect(build.state == .handedOff)
        await wait { build.t3Task != nil }
        #expect(t3.launched.count == 1)
        #expect(record.saved == 0)
    }

    @Test func noSwitchToT3WhenItIsNotConnected() async {
        let t3 = FakeT3()
        t3.isAvailable = false
        let queue = queue(t3)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let build = queue.enqueue(request("Bau mir ein Kartenspiel"), original: nil, generator: generator(slow), observer: nil)
        #expect(build.route == .orbit)
        #expect(!queue.canSwitch(build))
        queue.cancel(build)
    }

    @Test func theModelCanHandOff() async {
        let t3 = FakeT3()
        let queue = queue(t3)
        let provider = FakeProvider([#"{"handOff": {"reason": "Needs several screens."}}"#])
        let build = queue.enqueue(request("Ein Rezeptbuch"), original: nil, generator: generator(provider), observer: nil)
        await wait { build.t3Task != nil }
        #expect(build.route == .t3)
        #expect(build.decision?.reason == .model("Needs several screens."))
        #expect(provider.conversations.first?.request?.allowsHandOff == true)
        #expect(provider.conversations.first?.system.contains("hand_off_to_t3_code") == true)
    }

    @Test func whenT3DoesNotAnswerOrbitBuildsIt() async {
        let t3 = FakeT3()
        t3.launchError = ExecutorError.toolFailed("no such tool")
        let queue = queue(t3)
        let build = queue.enqueue(request("a quiz"), original: nil,
                                  generator: generator(FakeProvider([AIFixtures.manifestJSON])), observer: nil)
        await wait { build.state == .done }
        #expect(build.route == .orbit)
        #expect(build.notice != nil)
    }

    @Test func editsOfT3AppsGoBackToT3() async throws {
        let t3 = FakeT3()
        t3.t3Apps = ["hello"]
        let queue = queue(t3)
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        let build = queue.enqueue(MiniAppRequest(instruction: "Mach es blau", current: app, target: .replace(id: "hello", version: 1)),
                                  original: app, generator: generator(FakeProvider([])), observer: nil)
        #expect(build.route == .t3)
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
        #expect(notAllowed.conversations.first?.system.contains("hand_off_to_t3_code") == false)
        request.allowsHandOff = true
        await #expect(throws: HandOffToT3(reason: "Too big.")) {
            _ = try await MiniAppGenerator(provider: FakeProvider([reply]), prompt: prompt, maxRepairs: 0).generate(request)
        }
    }

    @Test func anthropicOffersTheHandOffToolOnlyWhenAllowed() throws {
        let provider = AnthropicProvider(apiKey: "k", model: "m", schema: ["type": "object"])
        var request = MiniAppRequest(instruction: "x", current: nil, target: .new(existingIDs: []))
        request.allowsHandOff = true
        let body = provider.body(for: AIConversation(system: "s", turns: [.user("u")], request: request))
        #expect(body["tools"]?.array?.compactMap { $0["name"]?.string } == ["save_miniapp", "report_missing_data", "hand_off_to_t3_code"])
        let response: JSONValue = ["stop_reason": "tool_use", "content": [
            ["type": "tool_use", "id": "toolu_3", "name": "hand_off_to_t3_code", "input": ["reason": "Several screens."]],
        ]]
        let reply = try AnthropicProvider.reply(from: response.encoded())
        #expect(ManifestExtractor.handOff(from: reply.text) == HandOffToT3(reason: "Several screens."))
    }
}

@MainActor
@Suite("Composer with T3 Code")
struct T3ComposerTests {
    @Test func anEditOfAT3AppLeavesTheSheetAtOnce() async throws {
        let t3 = FakeT3()
        t3.t3Apps = ["hello"]
        let queue = BuildQueue()
        queue.t3 = t3
        queue.t3PollInterval = .milliseconds(1)
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])
        let composer = MiniAppComposer(original: app, existingIDs: ["hello"], queue: queue) {
            MiniAppGenerator(provider: FakeProvider([]), prompt: prompt)
        }
        composer.instruction = "Mach es blau"
        composer.submit()
        #expect(composer.phase == .handedOff)
        #expect(composer.build == nil)
        #expect(queue.background.first?.route == .t3)
        #expect(composer.continueInBackground())
        queue.cancel(queue.builds[0])
    }

    @Test func buildWithT3InsteadClosesTheSheet() {
        let t3 = FakeT3()
        let queue = BuildQueue()
        queue.t3 = t3
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])
        let composer = MiniAppComposer(original: nil, existingIDs: [], queue: queue) {
            MiniAppGenerator(provider: slow, prompt: prompt)
        }
        composer.instruction = "Zeig meine Schritte"
        composer.submit()
        #expect(composer.canSwitchToT3)
        composer.switchToT3()
        #expect(composer.phase == .handedOff)
        #expect(queue.background.first?.state == .handedOff)
        queue.cancel(queue.builds[0])
    }
}
