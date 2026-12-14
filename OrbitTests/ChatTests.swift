import Foundation
import Testing

private let sleep = MiniAppRef(id: "sleep", name: "Sleep")
private let steps = MiniAppRef(id: "steps", name: "Schritte")
private let apps = [sleep, steps]
private let schlaf = MiniAppRef(id: "schlaf", name: "Schlaf")

@Suite("Prompt routing")
struct PromptRouterTests {
    @Test("Questions and chat go to the answer path", arguments: [
        "How many steps did I take today?",
        "How did I sleep?",
        "What's on my calendar?",
        "weather tomorrow?",
        "Wie viele Schritte bin ich heute gegangen?",
        "Wie habe ich geschlafen?",
        "Was steht heute in meinem Kalender?",
        "Wird es morgen regnen?",
        "What is the capital of France?",
        "Show me my sleep this week",
        "Zeig mir meinen Ruhepuls",
        "How do I make a widget?",
        "Wie baue ich ein Widget?",
        "What apps do I have?",
        "how do I delete an app?",
        "Wie kann ich eine App löschen?",
        // Negated build requests.
        "don't build an app, just tell me how many steps I have",
        "Bau keine App, sag mir nur wie viele Schritte ich habe",
        "Ich will keine neue App",
        "No widget please, just the number",
        // Questions about building.
        "what apps can you build?",
        "Which widgets can you make?",
        "Gibt es eine App für Wasser?",
        "Can you build apps?",
        "Is it possible to make a widget for sleep?",
        "Welche Apps kannst du bauen?",
        // Negated commands.
        "don't delete Sleep",
        "Lösche nicht die Schritte-App",
    ])
    func answers(_ prompt: String) {
        #expect(PromptRouter.intent(of: prompt, apps: apps) == .answer)
    }

    @Test("Explicit build requests build", arguments: [
        "Build me an app that shows my steps",
        "Make a widget for my resting heart rate",
        "Create a mini-app for water",
        "new mini-app",
        "Can you build me a sleep widget?",
        "Make this a mini-app",
        "Bau mir eine App für meine Schritte",
        "Erstelle eine Mini-App mit meinem Schlaf",
        "Mach mir ein Widget für Wasser",
        "Neue Mini-App für Koffein",
        "Schlaf-Widget bauen",
        "Kannst du mir ein Widget bauen?",
        "Could you make me an app for my water?",
        "build me an app",
        "bau mir eine App, die meine Schritte zeigt",
        "Erstelle eine App für Wasser",
        "neue App",
        "create a new mini app for sleep",
    ])
    func builds(_ prompt: String) {
        #expect(PromptRouter.intent(of: prompt, apps: apps) == .build)
    }

    @Test func changesNameAnExistingMiniApp() {
        #expect(PromptRouter.intent(of: "Change Sleep to show deep sleep", apps: apps) == .change(sleep))
        #expect(PromptRouter.intent(of: "Ändere Schritte: zeig einen Balken", apps: apps) == .change(steps))
        // No such mini-app: a question for the model.
        #expect(PromptRouter.intent(of: "Change the weather", apps: apps) == .answer)
    }

    @Test func changesAcrossLanguages() {
        // Across languages only when the request names an app.
        #expect(PromptRouter.intent(of: "change the Sleep app to show deep sleep", apps: [schlaf, steps]) == .change(schlaf))
        #expect(PromptRouter.intent(of: "Ändere die Schlaf-App: zeig den Tiefschlaf", apps: apps) == .change(sleep))
        #expect(PromptRouter.intent(of: "change Sleep to show deep sleep", apps: [schlaf, steps]) == .answer)
        #expect(PromptRouter.intent(of: "change Steps to show a bar", apps: [schlaf, steps]) == .change(steps))
    }

    @Test("Deleting data is not deleting a mini-app", arguments: [
        "delete my sleep data", "Lösche meine Schlafdaten", "remove my step count", "Delete my sleep history",
        "Lösche meine Schritt-Daten",
    ])
    func deletingDataIsAnswered(_ prompt: String) {
        #expect(PromptRouter.intent(of: prompt, apps: apps) == .reply(.healthData))
    }

    @Test("German compound data words are data, not a mini-app", arguments: [
        "Lösche meine Kalendereinträge", "Kalendereinträge löschen", "Lösche Kalendertermine", "Lösche meine Schlafwerte",
        "Lösche den Schlafverlauf", "Lösche meine Schlafeinträge", "Lösche die Schlafaufzeichnungen", "Schlafphasen löschen",
        "lösche Schlafdauer", "Lösche die Schrittezahl",
    ])
    func compoundDataWordsAreAnswered(_ prompt: String) {
        let kalender = MiniAppRef(id: "kalender", name: "Kalender")
        #expect(PromptRouter.intent(of: prompt, apps: [schlaf, steps, kalender]) == .reply(.healthData), "\(prompt)")
    }

    @Test func deleteNamesTheAppWithOrWithoutMini() {
        #expect(PromptRouter.intent(of: "lösche die App Schritte", apps: apps) == .manage(.delete, .one(steps)))
        #expect(PromptRouter.intent(of: "Lösche die Mini-App Schritte", apps: apps) == .manage(.delete, .one(steps)))
        #expect(PromptRouter.intent(of: "delete the app Sleep", apps: apps) == .manage(.delete, .one(sleep)))
        #expect(PromptRouter.intent(of: "delete the mini-app Sleep", apps: apps) == .manage(.delete, .one(sleep)))
    }

    @Test func inflectionsStillFindTheApp() {
        let kalender = MiniAppRef(id: "kalender", name: "Kalender")
        #expect(PromptRouter.intent(of: "Lösche die Schlaf-App", apps: [schlaf, steps, kalender]) == .manage(.delete, .one(schlaf)))
        #expect(PromptRouter.intent(of: "Lösche den Kalender", apps: [schlaf, steps, kalender]) == .manage(.delete, .one(kalender)))
    }

    @Test func deleteNothingOrEverything() {
        #expect(PromptRouter.intent(of: "lösche nichts", apps: apps) == .reply(.nothing))
        #expect(PromptRouter.intent(of: "remove nothing", apps: apps) == .reply(.nothing))
        #expect(PromptRouter.intent(of: "delete all apps", apps: apps) == .reply(.bulkDelete))
        #expect(PromptRouter.intent(of: "Lösche alle Mini-Apps", apps: apps) == .reply(.bulkDelete))
        #expect(PromptRouter.intent(of: "Lösche alle Apps", apps: apps) == .reply(.bulkDelete))
        #expect(ChatNotice.healthData.text(german: false).contains("Health app"))
        #expect(ChatNotice.healthData.text(german: true).contains("Health-App"))
    }

    @Test func deleteAcrossLanguagesNeedsAnAppWord() {
        // Naming an app: the same topic in the other language finds it, in both directions.
        #expect(PromptRouter.intent(of: "Lösche die Schlaf-App", apps: apps) == .manage(.delete, .one(sleep)))
        #expect(PromptRouter.intent(of: "delete the sleep app", apps: [schlaf, steps]) == .manage(.delete, .one(schlaf)))
        let counter = MiniAppRef(id: "schrittzahler", name: "Schrittzähler")
        #expect(PromptRouter.intent(of: "remove the Steps widget", apps: [sleep, counter]) == .manage(.delete, .one(counter)))
        #expect(PromptRouter.intent(of: "Entferne das Schritte-Widget", apps: [sleep, MiniAppRef(id: "step-count", name: "Steps")])
                == .manage(.delete, .one(MiniAppRef(id: "step-count", name: "Steps"))))
        // A bare topic needs the name or id.
        #expect(PromptRouter.intent(of: "lösche Schlaf", apps: apps) == .manage(.delete, .none("schlaf")))
        #expect(PromptRouter.intent(of: "delete sleep", apps: [schlaf, steps]) == .manage(.delete, .none("sleep")))
        // Data words are still refused.
        #expect(PromptRouter.intent(of: "Lösche meine Schlafdaten-App", apps: apps) == .reply(.healthData))
        #expect(PromptRouter.intent(of: "delete the sleep data app", apps: [schlaf]) == .reply(.healthData))
        // Opening may go by topic.
        #expect(PromptRouter.intent(of: "Öffne Schlaf", apps: apps) == .manage(.open, .one(sleep)))
    }

    @Test("Delete commands, English and German", arguments: [
        ("delete the Sleep app", sleep),
        ("Delete Sleep", sleep),
        ("remove Steps", steps),
        ("Please remove the steps widget", steps),
        ("Lösche die Schlaf-App", schlaf),
        ("Bitte lösche Schritte", steps),
        ("Kannst du die Schlaf-App löschen?", schlaf),
        ("Entferne Schritte", steps),
        ("get rid of the sleep app", sleep),
    ])
    func deletes(_ prompt: String, _ app: MiniAppRef) {
        #expect(PromptRouter.intent(of: prompt, apps: apps + [schlaf]) == .manage(.delete, .one(app)))
    }

    @Test func opens() {
        #expect(PromptRouter.intent(of: "open Sleep", apps: apps) == .manage(.open, .one(sleep)))
        #expect(PromptRouter.intent(of: "Öffne Schritte", apps: apps) == .manage(.open, .one(steps)))
        #expect(PromptRouter.intent(of: "Schritte öffnen", apps: apps) == .manage(.open, .one(steps)))
    }

    @Test func deleteWithoutMatchNamesTheRequest() {
        guard case .manage(.delete, .none(let name)) = PromptRouter.intent(of: "delete the weather app", apps: apps) else {
            Issue.record("expected no match")
            return
        }
        #expect(name == "weather")
        guard case .manage(.delete, .none) = PromptRouter.intent(of: "Lösche Wetter", apps: apps) else {
            Issue.record("expected no match")
            return
        }
    }
}

@Suite("Mini-app target resolution")
struct MiniAppResolverTests {
    @Test func exactNameOrID() {
        #expect(MiniAppResolver.resolve("Sleep", in: apps) == .one(sleep))
        #expect(MiniAppResolver.resolve("schritte", in: apps) == .one(steps))
        #expect(MiniAppResolver.resolve("steps", in: apps) == .one(steps))
        #expect(MiniAppResolver.resolve("the Sleep app", in: apps) == .one(sleep))
    }

    @Test func fuzzy() {
        // A typo, a prefix, and the same topic in the other language.
        #expect(MiniAppResolver.resolve("Schrite", in: apps) == .one(steps))
        #expect(MiniAppResolver.resolve("Slep", in: [sleep, MiniAppRef(id: "water", name: "Wasser")]) == .none("Slep"))
        #expect(MiniAppResolver.resolve("Schlaf", in: apps) == .one(sleep))
        #expect(MiniAppResolver.resolve("step", in: apps) == .one(steps))
        let resting = MiniAppRef(id: "resting-heart-rate", name: "Ruhepuls")
        #expect(MiniAppResolver.resolve("resting heart rate", in: apps + [resting]) == .one(resting))
    }

    @Test func noMatch() {
        #expect(MiniAppResolver.resolve("Weather", in: apps) == .none("Weather"))
        #expect(MiniAppResolver.resolve("Wetter", in: apps) == .none("Wetter"))
        #expect(MiniAppResolver.resolve("Sleep", in: []) == .none("Sleep"))
    }

    @Test func deleteMatchesOnlyByNameOrID() {
        #expect(MiniAppResolver.resolve("Schlaf", in: apps, minimumScore: 2) == .none("Schlaf"))
        #expect(MiniAppResolver.resolve("Slee", in: apps, minimumScore: 2) == .one(sleep))
    }

    @Test func ambiguous() {
        let week = MiniAppRef(id: "sleep-week", name: "Sleep week")
        let score = MiniAppRef(id: "sleep-score", name: "Sleep score")
        #expect(MiniAppResolver.resolve("sleep", in: [week, score, steps]) == .several([week, score]))
        #expect(MiniAppResolver.resolve("Schlaf", in: [week, score, steps]) == .several([week, score]))
        // The exact name wins over partial matches.
        #expect(MiniAppResolver.resolve("sleep", in: [week, score, sleep]) == .one(sleep))
        #expect(MiniAppResolver.resolve("sleep score", in: [week, score]) == .one(score))
    }
}

@Suite("Chat data")
struct ChatDataTests {
    let context = DataContext(snapshot: DataSnapshot(points: DataSnapshot.steps(6_843, at: Date(timeIntervalSince1970: 1_800_000_000))),
                              date: Date(timeIntervalSince1970: 1_800_000_100), locale: Locale(identifier: "en_US"),
                              timeZone: TimeZone(identifier: "UTC")!)

    @Test func readsValuesLikeTheMiniApps() {
        let readings = ChatData.read(["health.steps.today", "health.steps.progress", "health.sleep.asleep", "nope", "calendar.today.count"],
                                     context: context, access: [.health: .requested, .calendar: .denied])
        #expect(readings.map(\.status) == [.ok, .ok, .noData, .unknownKey, .noAccess])
        #expect(readings[0].value == "6,843")
        #expect(readings[0].number == 6_843)
        #expect(readings[0].label == "Steps today")
        #expect(readings[1].value == "68.4%")
        #expect(readings[4].permission == .calendar)
    }

    @Test func unknownAccessNeverClaimsDenied() {
        let readings = ChatData.read(["calendar.today.count"], context: context, access: [:])
        #expect(readings[0].status == .noData)
    }

    @Test func labels() {
        #expect(ChatData.label(for: "health.restingHeartRate.avg7d") == "Resting heart rate (7-day average)")
        #expect(ChatData.label(for: "health.activeEnergyBurned.today") == "Active energy burned today")
        #expect(ChatData.label(for: "calendar.next2.title") == "Calendar next 2 title")
        #expect(ChatData.label(for: "device.battery.level") == "Battery level")
    }

    @Test func suggestsKeysForQuestions() {
        #expect(ChatData.suggestedKeys(for: "How many steps did I take today?").contains("health.steps.today"))
        #expect(ChatData.suggestedKeys(for: "Wie habe ich geschlafen?").contains("health.sleep.asleep"))
        #expect(ChatData.suggestedKeys(for: "What's on my calendar?").contains("calendar.next.title"))
        #expect(ChatData.suggestedKeys(for: "Wird es regnen?").contains("weather.precipitation"))
        #expect(ChatData.suggestedKeys(for: "What is the capital of France?").isEmpty)
    }

    @Test func searchFindsKeys() {
        #expect(ChatData.search("heart rate").contains { $0.key == "health.heartRate.latest" })
        #expect(ChatData.search("calendar").contains { $0.key == "calendar.today.count" })
    }

    @Test func toolResultCarriesNoValueForMissingData() throws {
        let readings = ChatData.read(["health.steps.today", "health.sleep.asleep"], context: context, access: [:])
        let json = try JSONValue.decode(Data(ChatData.toolResult(readings, context: context).utf8))
        #expect(json["results"]?.array?.first?["value"] == "6,843")
        #expect(json["results"]?.array?.last?["status"] == "no_data")
        #expect(json["results"]?.array?.last?["value"] == nil)
    }
}

/// Reads from a fixed snapshot.
struct FakeChatData: ChatDataSource {
    var context: DataContext
    var access: [Permission: DataAccess] = [:]

    func read(_ keys: [String]) async -> [DataReading] { ChatData.read(keys, context: context, access: access) }
    func toolResult(_ readings: [DataReading]) async -> String { ChatData.toolResult(readings, context: context) }
}

/// Answers with scripted replies and records the requests.
final class ScriptedChatModel: ChatModel, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [ChatModelReply]
    private(set) var requests: [ChatModelRequest] = []

    init(_ replies: [ChatModelReply]) { self.replies = replies }

    func respond(_ request: ChatModelRequest) async throws -> ChatModelReply {
        lock.withLock {
            requests.append(request)
            return replies.isEmpty ? ChatModelReply(text: "") : replies.removeFirst()
        }
    }
}

@Suite("Chat engines")
struct ChatEngineTests {
    let data = FakeChatData(context: DataContext(snapshot: DataSnapshot(points: DataSnapshot.steps(6_843, at: .now)),
                                                 locale: Locale(identifier: "en_US")))

    @Test func toolLoopReadsDataThenAnswers() async throws {
        let model = ScriptedChatModel([
            ChatModelReply(text: "", calls: [ChatToolCall(id: "t1", name: "read_data", arguments: ["keys": ["health.steps.today"]])]),
            ChatModelReply(text: "You took 6,843 steps today."),
        ])
        let outcome = try await ToolChatEngine(model: model, data: data).respond(to: "How many steps today?", context: ChatContext()) { _ in }
        guard case .answer(let text, let readings) = outcome else { Issue.record("no answer"); return }
        #expect(text == "You took 6,843 steps today.")
        #expect(readings.map(\.label) == ["Steps today"])
        #expect(model.requests.count == 2)
        guard case .toolOutputs(let outputs) = model.requests[1].items.last else { Issue.record("no tool output"); return }
        #expect(outputs[0].callID == "t1")
        #expect(outputs[0].content.contains("6,843"))
        // The first request hints the keys.
        guard case .user(let first) = model.requests[0].items.last else { Issue.record("no user turn"); return }
        #expect(first.contains("health.steps.today"))
    }

    @Test func buildAndManageAreDecisionsNotActions() async throws {
        let build = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "b", name: "build_miniapp", arguments: ["instruction": "A water tracker"])])])
        #expect(try await ToolChatEngine(model: build, data: data).respond(to: "x", context: ChatContext()) { _ in } == .build(instruction: "A water tracker"))
        let delete = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "d", name: "manage_miniapp", arguments: ["action": "delete", "name": "Sleep"])])])
        #expect(try await ToolChatEngine(model: delete, data: data).respond(to: "x", context: ChatContext()) { _ in } == .manage(.delete, name: "Sleep"))
    }

    @Test func lastRoundForbidsTools() async throws {
        let call = ChatModelReply(text: "", calls: [ChatToolCall(id: "l", name: "list_data_keys", arguments: ["query": "sleep"])])
        let model = ScriptedChatModel(Array(repeating: call, count: 3) + [ChatModelReply(text: "Done")])
        let outcome = try await ToolChatEngine(model: model, data: data, maxRounds: 3).respond(to: "x", context: ChatContext()) { _ in }
        #expect(outcome == .answer(text: "Done", readings: []))
        #expect(model.requests.map(\.allowTools) == [true, true, true, false])
    }

    @Test func plannedEngineReadsTheKeysItselfAndHandsThemToTheModel() async throws {
        let prompts = Prompts()
        let engine = PlannedChatEngine(pickTypes: nil, answer: { instructions, prompt in
            prompts.append(instructions + "|" + prompt)
            return "  You took 6,843 steps. "
        }, data: data)
        let history = [ChatExchange(question: "Hi", answer: "Hello!")]
        let outcome = try await engine.respond(to: "How many steps today?", context: ChatContext(history: history)) { _ in }
        guard case .answer(let text, let readings) = outcome else { Issue.record("no answer"); return }
        #expect(text == "You took 6,843 steps.")
        #expect(readings.contains { $0.key == "health.steps.today" && $0.status == .ok })
        #expect(prompts.all[0].contains("- Steps today: 6,843"))
        #expect(prompts.all[0].contains("Earlier: Hi"))
    }

    @Test func demoAnswersFromDemoValues() async throws {
        let outcome = try await DemoChat.engine(data: data).respond(to: "How many steps did I take today?", context: ChatContext()) { _ in }
        guard case .answer(let text, _) = outcome else { Issue.record("no answer"); return }
        #expect(text == "You’ve taken 6,843 steps today, 68.4% of your 10,000 goal.")
        let german = try await DemoChat.engine(data: data).respond(to: "Wie viele Schritte habe ich heute?", context: ChatContext()) { _ in }
        guard case .answer(let deText, _) = german else { Issue.record("no answer"); return }
        #expect(deText.hasPrefix("Du bist heute 6.843 Schritte") || deText.hasPrefix("Du bist heute 6,843 Schritte"))
    }

    @Test func deepSeekFallsBackToTwoStepsWhenToolsAreRejected() async throws {
        struct Rejecting: ChatEngine {
            func respond(to question: String, context: ChatContext, progress: @escaping @Sendable (ChatProgress) -> Void) async throws -> ChatOutcome {
                throw AIError.badRequest(.deepseek, "tools not supported")
            }
        }
        let model = ScriptedChatModel([ChatModelReply(text: "6,843 steps.")])
        let engine = FallbackChatEngine(primary: Rejecting(), fallback: TwoStepChat.engine(model: model, data: data))
        let outcome = try await engine.respond(to: "How many steps today?", context: ChatContext()) { _ in }
        guard case .answer(let text, _) = outcome else { Issue.record("no answer"); return }
        #expect(text == "6,843 steps.")
        #expect(model.requests.first?.tools.isEmpty == true)
    }
}

final class Prompts: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    var all: [String] { lock.withLock { items } }
    func append(_ text: String) { lock.withLock { items.append(text) } }
}

@Suite("Chat wire formats")
struct ChatWireTests {
    let request = ChatModelRequest(system: "S", context: "C", items: [
        .user("How many steps?"),
        .assistant(ChatModelReply(text: "", calls: [ChatToolCall(id: "c1", name: "read_data", arguments: ["keys": ["health.steps.today"]])])),
        .toolOutputs([ChatToolOutput(callID: "c1", name: "read_data", content: "{}")]),
    ], tools: ChatPrompt.tools)

    @Test func anthropic() throws {
        let body = AnthropicProvider(apiKey: "k", model: "m", schema: [:]).chatBody(for: request)
        #expect(body["system"]?.array?.count == 2)
        #expect(body["tool_choice"]?["type"] == "auto")
        #expect(body["tools"]?.array?.map { $0["name"]?.string ?? "" } == ["read_data", "list_data_keys", "build_miniapp", "manage_miniapp", "manage_shortcut",
                                                                         "find_app_icon", "set_app_icon"])
        let messages = try #require(body["messages"]?.array)
        #expect(messages[1]["content"]?.array?.first?["type"] == "tool_use")
        #expect(messages[2]["content"]?.array?.first?["tool_use_id"] == "c1")

        let reply = try AnthropicProvider.chatReply(from: ["stop_reason": "tool_use", "content": [
            ["type": "text", "text": "Let me check."],
            ["type": "tool_use", "id": "x", "name": "read_data", "input": ["keys": ["health.steps.today"]]],
        ]])
        #expect(reply.text == "Let me check.")
        #expect(reply.calls == [ChatToolCall(id: "x", name: "read_data", arguments: ["keys": ["health.steps.today"]])])
    }

    @Test func deepSeek() throws {
        let body = DeepSeekProvider(apiKey: "k", model: "deepseek-flash").chatBody(for: request)
        #expect(body["response_format"] == nil)
        #expect(body["tool_choice"] == "auto")
        let messages = try #require(body["messages"]?.array)
        #expect(messages[0]["content"] == "S\n\nC")
        #expect(messages[2]["tool_calls"]?.array?.first?["function"]?["arguments"] == "{\"keys\":[\"health.steps.today\"]}")
        #expect(messages[3]["role"] == "tool")
        #expect(messages[3]["tool_call_id"] == "c1")

        let data = Data("""
        {"choices": [{"finish_reason": "tool_calls", "message": {"content": "", "tool_calls": [
          {"id": "call_1", "type": "function", "function": {"name": "read_data", "arguments": "{\\"keys\\": [\\"health.sleep.asleep\\"]}"}}]}}]}
        """.utf8)
        let reply = try DeepSeekProvider.chatReply(from: data)
        #expect(reply.calls == [ChatToolCall(id: "call_1", name: "read_data", arguments: ["keys": ["health.sleep.asleep"]])])
    }
}

@MainActor
@Suite("Chat session")
struct ChatSessionTests {
    final class Recorder {
        var built: [(MiniAppRef?, String)] = []
        var deleted: [MiniAppRef] = []
        var opened: [MiniAppRef] = []
    }

    func session(_ engine: any ChatEngine, recorder: Recorder, apps list: [MiniAppRef] = apps) -> ChatSession {
        var current = list
        let session = ChatSession(apps: { current }, synced: { true }) { engine }
        session.actions = ChatActions(build: { recorder.built.append(($0, $1)) },
                                      open: { recorder.opened.append($0) },
                                      delete: { app in
                                          recorder.deleted.append(app)
                                          current.removeAll { $0 == app }
                                      })
        return session
    }

    let data = FakeChatData(context: DataContext(snapshot: DataSnapshot(points: DataSnapshot.steps(6_843, at: .now)),
                                                 locale: Locale(identifier: "en_US")))

    @Test func answersAndKeepsTheConversation() async {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder: recorder)
        await chat.send("How many steps did I take today?")?.value
        #expect(chat.messages.count == 2)
        #expect(chat.messages[1].sources == ["Steps today", "Step goal", "Step goal progress"])
        #expect(chat.messages[1].canBecomeMiniApp)
        #expect(chat.history == [ChatExchange(question: "How many steps did I take today?", answer: chat.messages[1].text)])
        chat.makeMiniApp(from: chat.messages[1])
        #expect(recorder.built.first?.1.contains("health.steps.today") == true)
    }

    @Test func explicitBuildSkipsTheModel() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder: recorder)
        #expect(chat.send("Build me a widget for my water") == nil)
        #expect(recorder.built.count == 1)
        #expect(recorder.built[0].0 == nil)
    }

    @Test func deleteWaitsForConfirmation() async {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder: recorder)
        chat.send("Lösche die Sleep-App")
        #expect(recorder.deleted.isEmpty)
        let card = chat.messages.last!
        #expect(card.card == .confirmDelete(sleep))
        #expect(card.text.contains("Executor"))
        // Deleting is all the prompt asked for: home shows the small dialog instead of the chat.
        #expect(chat.deleteConfirmation?.id == card.id)
        await chat.confirmDelete(in: card)?.value
        #expect(chat.deleteConfirmation == nil)
        #expect(recorder.deleted == [sleep])
        #expect(chat.messages.last?.text == "“Sleep” deleted.")
        // The card is gone: a second tap does nothing.
        #expect(chat.confirmDelete(in: card) == nil)
    }

    @Test func cancelKeepsTheMiniApp() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder: recorder)
        chat.send("delete Steps")
        chat.cancelCard(in: chat.messages.last!)
        #expect(recorder.deleted.isEmpty)
        #expect(chat.messages.last?.text == "Okay, “Schritte” stays.")
    }

    @Test func modelProposalAlsoNeedsConfirmation() async {
        let recorder = Recorder()
        let model = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "d", name: "manage_miniapp", arguments: ["action": "delete", "name": "sleep"])])])
        let chat = session(ToolChatEngine(model: model, data: data), recorder: recorder)
        await chat.send("I don't need my sleep thing anymore, get it off")?.value
        #expect(recorder.deleted.isEmpty)
        #expect(chat.messages.last?.card == .confirmDelete(sleep))
    }

    @Test func modelProposalsGetTheSameChecks() async {
        let recorder = Recorder()
        let data = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "d", name: "manage_miniapp", arguments: ["action": "delete", "name": "sleep data"])])])
        let chat = session(ToolChatEngine(model: data, data: self.data), recorder: recorder)
        await chat.send("I want my sleep stuff gone")?.value
        #expect(chat.messages.last?.text == ChatNotice.healthData.text(german: false))
        #expect(chat.messages.last?.card == nil)

        let topic = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "d", name: "manage_miniapp", arguments: ["action": "delete", "name": "Schlaf"])])])
        let other = session(ToolChatEngine(model: topic, data: self.data), recorder: recorder)
        await other.send("weg mit dem Ding für die Nacht")?.value
        #expect(other.messages.last?.card == nil)
        #expect(recorder.deleted.isEmpty)
    }

    @Test func notices() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder: recorder)
        chat.send("Lösche meine Schlafdaten")
        #expect(chat.messages.last?.text == ChatNotice.healthData.text(german: true))
        chat.send("remove nothing")
        #expect(chat.messages.last?.text == "Okay, nothing deleted.")
        #expect(recorder.deleted.isEmpty)
    }

    @Test func ambiguousAsksWhichOne() {
        let recorder = Recorder()
        let week = MiniAppRef(id: "sleep-week", name: "Sleep week")
        let score = MiniAppRef(id: "sleep-score", name: "Sleep score")
        let chat = session(DemoChat.engine(data: data), recorder: recorder, apps: [week, score])
        chat.send("delete sleep")
        let card = chat.messages.last!
        #expect(card.card == .choose(.delete, [week, score]))
        #expect(chat.deleteConfirmation == nil)
        chat.choose(score, in: card)
        #expect(chat.messages.last?.card == .confirmDelete(score))
        // The choice already happened in the chat: the confirmation stays there.
        #expect(chat.deleteConfirmation == nil)
        #expect(recorder.deleted.isEmpty)
    }

    @Test func noMatchDeletesNothing() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder: recorder)
        chat.send("delete the weather app")
        #expect(chat.messages.last?.card == nil)
        #expect(chat.messages.last?.text == "I couldn’t find an app called “weather”. Your apps: Sleep, Schritte.")
        #expect(recorder.deleted.isEmpty)
    }

    @Test func opensByName() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder: recorder)
        chat.send("öffne Schritte")
        #expect(recorder.opened == [steps])
    }
}
