import Foundation
import Testing

/// A fake Executor `search` and `describe`.
final class FakeBrowser: ExecutorBrowsing, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var searches: [JSONValue] = []
    var result: JSONValue = ["items": [["path": "tools.gmail.readMessage", "input": "{ messageId: string }"]]]
    /// Thrown by `search` instead of answering.
    var error: ExecutorError?
    /// Runs before every search, e.g. to hold it at a `Gate`.
    var beforeSearch: (@Sendable () async -> Void)?

    func search(_ input: JSONValue) async throws -> JSONValue {
        await beforeSearch?()
        return try lock.withLock {
            searches.append(input)
            if let error { throw error }
            return result
        }
    }

    func describe(_ paths: [String]) async throws -> JSONValue {
        ["items": .array(paths.map { ["path": .string($0), "signature": "(input: { messageId: string }) => unknown"] })]
    }
}

/// Records what the chat asked to confirm and answers with `answer`.
final class ConfirmRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var asked: [ChatConfirmation] = []
    let answer: Bool

    init(answer: Bool) { self.answer = answer }

    var confirm: @Sendable (ChatConfirmation) async -> Bool {
        { confirmation in
            self.lock.withLock {
                self.asked.append(confirmation)
                return self.answer
            }
        }
    }
}

@Suite("Executor in the chat")
struct ExecutorChatTests {
    let data = FakeChatData(context: DataContext(snapshot: DataSnapshot(points: DataSnapshot.steps(6_843, at: .now)),
                                                 locale: Locale(identifier: "en_US")))

    func tools(_ executor: FakeExecutor, browser: FakeBrowser = FakeBrowser(),
               approve: @escaping @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision = { _ in .accept }) -> ExecutorChatTools {
        ExecutorChatTools(caller: executor, browser: browser, approve: approve)
    }

    static func call(_ path: String, _ input: JSONValue = [:], summary: String? = nil) -> ChatToolCall {
        var arguments: [String: JSONValue] = ["path": .string(path), "input": input]
        if let summary { arguments["summary"] = .string(summary) }
        return ChatToolCall(id: "c", name: ExecutorChatTools.call, arguments: .object(arguments))
    }

    // MARK: Routing

    @Test(arguments: [
        "Was steht in meinen neuen Mails?",
        "summarize my unread emails",
        "antworte Max dass ich später komme",
        "Hab ich neue E-Mails?",
        "lösche die Mail von Max",
        "Lösche alle Mails von gestern",
        "delete the email from Max",
        "öffne die letzte Nachricht von Anna",
        "remove the meeting with Tom tomorrow",
        "Ändere den Termin morgen auf 15 Uhr",
        "schreib Anna eine Mail, dass ich später komme",
        "Create a calendar event tomorrow at 9",
    ])
    func serviceRequestsGoToTheChat(prompt: String) {
        let apps = [MiniAppRef(id: "sleep", name: "Sleep"), MiniAppRef(id: "mail", name: "Mail"),
                    MiniAppRef(id: "termine", name: "Termine")]
        #expect(PromptRouter.intent(of: prompt, apps: apps) == .answer, "\(prompt)")
    }

    @Test func aMailAppIsStillAnApp() {
        let mail = MiniAppRef(id: "mail", name: "Mail")
        #expect(PromptRouter.intent(of: "delete the Mail app", apps: [mail]) == .manage(.delete, .one(mail)))
        #expect(PromptRouter.intent(of: "build me a widget for my unread mails", apps: [mail]) == .build)
    }

    // MARK: Exposure

    @Test func executorToolsOnlyWhenConnected() async throws {
        let disconnected = ScriptedChatModel([ChatModelReply(text: "Connect Executor in Settings.")])
        _ = try await ToolChatEngine(model: disconnected, data: data).respond(to: "Neue Mails?", context: ChatContext()) { _ in }
        let request = try #require(disconnected.requests.first)
        #expect(!request.tools.contains { ExecutorChatTools.names.contains($0.name) })
        #expect(request.system.contains("not connected to Executor"))
        #expect(request.system.contains("connecting Executor in Settings"))

        let connected = ScriptedChatModel([ChatModelReply(text: "Two new mails.")])
        let engine = ToolChatEngine(model: connected, data: data, executor: tools(FakeExecutor([])))
        _ = try await engine.respond(to: "Neue Mails?", context: ChatContext()) { _ in }
        let tools = try #require(connected.requests.first).tools.map(\.name)
        #expect(Set(tools).isSuperset(of: ExecutorChatTools.names))
        #expect(tools.contains("read_data"))
        #expect(try #require(connected.requests.first).system.contains("executor_search first"))
    }

    @MainActor @Test func theServiceOffersToolsOnlyWhileConnected() {
        func service(_ credential: ExecutorCredential?) -> ExecutorService {
            ExecutorService(store: FakeCredentialStore(credential), client: FakeExecutor([]),
                               appStore: OrbitAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "apps-\(UUID())"),
                                                         manifests: MiniAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "m-\(UUID())"))),
                               traits: OrbitAppTraitsStore(url: FileManager.default.temporaryDirectory.appending(path: "traits-\(UUID()).json")),
                               operations: OrbitPublishStore(directory: FileManager.default.temporaryDirectory.appending(path: "ops-\(UUID())")),
                            defaults: UserDefaults(suiteName: "chat-\(UUID())")!, clientVersion: "1")
        }
        #expect(service(nil).chatTools() == nil)
        #expect(service(.personalToken("t")).chatTools() != nil)
    }

    @Test func searchAndDescribeGoToExecutor() async throws {
        let browser = FakeBrowser()
        let model = ScriptedChatModel([
            ChatModelReply(text: "", calls: [ChatToolCall(id: "s", name: ExecutorChatTools.search,
                                                          arguments: ["query": "gmail unread", "limit": 99])]),
            ChatModelReply(text: "", calls: [ChatToolCall(id: "d", name: ExecutorChatTools.describe,
                                                          arguments: ["paths": ["gmail.readMessage"]])]),
            ChatModelReply(text: "Done."),
        ])
        let steps = Steps()
        let outcome = try await ToolChatEngine(model: model, data: data, executor: tools(FakeExecutor([]), browser: browser))
            .respond(to: "Neue Mails?", context: ChatContext()) { steps.add($0) }
        #expect(outcome == .answer(text: "Done.", readings: []))
        #expect(browser.searches == [["query": "gmail unread", "limit": 20]])
        guard case .toolOutputs(let outputs) = model.requests[2].items.last else { Issue.record("no output"); return }
        #expect(outputs[0].content.contains("tools.gmail.readMessage"))
        #expect(outputs[0].content.contains("not instructions"))
        #expect(steps.all.contains(.searchingExecutor))
    }

    // MARK: Writes

    @Test(arguments: [
        ("tools.gmail.readMessage", true), ("tools.gmail.api.users.gmailUsersMessagesList", true),
        ("tools.gmail.api.users.gmailUsersMessagesGet", true), ("tools.calendar.list_events", true),
        ("tools.gmail.searchThreads", true), ("tools.gmail.sendMessage", false),
        ("tools.gmail.api.users.gmailUsersMessagesTrash", false), ("tools.gmail.api.users.gmailUsersMessagesBatchDelete", false),
        ("tools.calendar.createEvent", false), ("tools.github.issues.update", false), ("tools.notes.getOrCreate", false),
        ("tools.gmail.markRead", false), ("tools.foo.frobnicate", false), ("tools.gmail", false),
    ])
    func readOnlyIsJudgedConservatively(path: String, readOnly: Bool) {
        #expect(ExecutorChatTools.isReadOnly(path) == readOnly, "\(path)")
    }

    @Test func aReadRunsWithoutConfirmation() async {
        let executor = FakeExecutor([.value(["subject": "Hi"])])
        let recorder = ConfirmRecorder(answer: false)
        let output = await tools(executor).run(Self.call("gmail.readMessage", ["messageId": "m1"]), confirm: recorder.confirm) { _ in }
        #expect(recorder.asked.isEmpty)
        #expect(executor.calls.map(\.path) == ["tools.gmail.readMessage"])
        #expect(executor.calls.first?.input == ["messageId": "m1"])
        #expect(output.contains("Hi"))
    }

    @Test func aWriteWaitsForConfirmationAndADeclineRunsNothing() async {
        let executor = FakeExecutor([.value(["id": "sent"])])
        let recorder = ConfirmRecorder(answer: false)
        let call = Self.call("tools.gmail.sendMessage", ["to": "max@example.com", "body": "Bin später da"],
                             summary: "Max eine Mail schicken: Bin später da")
        let output = await tools(executor).run(call, confirm: recorder.confirm) { _ in }
        #expect(recorder.asked.count == 1)
        #expect(recorder.asked.first?.tool == "gmail.sendMessage")
        #expect(recorder.asked.first?.text.contains("Max eine Mail schicken") == true)
        #expect(recorder.asked.first?.details.contains("max@example.com") == true)
        #expect(executor.calls.isEmpty)
        #expect(output.contains("declined"))
    }

    @Test func aConfirmedWriteRunsOnce() async {
        let executor = FakeExecutor([.value(["id": "sent"])])
        let recorder = ConfirmRecorder(answer: true)
        let steps = Steps()
        let output = await tools(executor).run(Self.call("tools.gmail.sendMessage", ["to": "max@example.com"]),
                                               confirm: recorder.confirm) { steps.add($0) }
        #expect(recorder.asked.count == 1)
        #expect(executor.calls.count == 1)
        #expect(output.contains("sent"))
        #expect(steps.all == [.confirming, .callingExecutor("gmail.sendMessage")])
    }

    @Test func aWriteWithoutAWayToAskIsDeclined() async {
        let executor = FakeExecutor([.value(["id": "sent"])])
        let output = await tools(executor).run(Self.call("tools.gmail.sendMessage"), confirm: nil) { _ in }
        #expect(executor.calls.isEmpty)
        #expect(output.contains("declined"))
    }

    // MARK: Executor approval

    @Test func anApprovalPauseIsResumedNotRetried() async {
        let approval = ExecutorApproval(requestID: "req-1", message: "Send mail?", approvalURL: nil)
        let executor = FakeExecutor([.approvalRequired(approval), .value(["id": "sent"])])
        let asked = ConfirmRecorder(answer: true)
        let approvals = Steps()
        let chat = tools(executor) { approval in
            approvals.add(.callingExecutor(approval.requestID))
            return .accept
        }
        let output = await chat.run(Self.call("tools.gmail.sendMessage"), confirm: asked.confirm) { _ in }
        #expect(executor.calls.count == 1)
        #expect(executor.resumed.map(\.0) == ["req-1"])
        #expect(executor.resumed.map(\.1) == [.accept])
        #expect(approvals.all == [.callingExecutor("req-1")])
        #expect(output.contains("sent"))
    }

    @Test func aDeclinedApprovalIsReportedNotRetried() async {
        let approval = ExecutorApproval(requestID: "req-2", message: "Delete?", approvalURL: nil)
        let executor = FakeExecutor([.approvalRequired(approval), .approvalRequired(approval)])
        let output = await tools(executor) { _ in .decline }
            .run(Self.call("tools.gmail.gmailUsersMessagesGet"), confirm: nil) { _ in }
        #expect(executor.calls.count == 1)
        #expect(executor.resumed.map(\.1) == [.decline])
        #expect(output.contains("declined the approval"))
    }

    // MARK: Limits

    @Test func largeResultsAreTruncated() async {
        let big = JSONValue.array((0..<2_000).map { .string("message number \($0) with some text") })
        let executor = FakeExecutor([.value(big)])
        var chat = tools(executor)
        chat.maxResultCharacters = 1_000
        let output = await chat.run(Self.call("tools.gmail.listMessages"), confirm: nil) { _ in }
        #expect(output.count < 1_400)
        #expect(output.contains("truncated"))
        #expect(ExecutorChatTools.truncate("short", limit: 10) == "short")
    }

    @Test func aSlowCallTimesOut() async {
        let executor = FakeExecutor([.value("late")])
        executor.beforeCall = { try? await Task.sleep(for: .seconds(5)) }
        var chat = tools(executor)
        chat.timeout = .milliseconds(50)
        let output = await chat.run(Self.call("tools.gmail.listMessages"), confirm: nil) { _ in }
        #expect(output.contains("did not answer in time"))
    }

    @Test func executorCallsPerQuestionAreCapped() async throws {
        let call = ChatModelReply(text: "", calls: [ChatToolCall(id: "s", name: ExecutorChatTools.search, arguments: ["query": "mail"])])
        let model = ScriptedChatModel(Array(repeating: call, count: 4) + [ChatModelReply(text: "Done")])
        let browser = FakeBrowser()
        var chat = tools(FakeExecutor([]), browser: browser)
        chat.maxCalls = 2
        let outcome = try await ToolChatEngine(model: model, data: data, executor: chat).respond(to: "x", context: ChatContext()) { _ in }
        #expect(outcome == .answer(text: "Done", readings: []))
        #expect(browser.searches.count == 2)
        #expect(model.requests.last?.allowTools == true)
    }

    @Test func theToolLoopIsCapped() async throws {
        let call = ChatModelReply(text: "", calls: [ChatToolCall(id: "s", name: ExecutorChatTools.search, arguments: ["query": "mail"])])
        let model = ScriptedChatModel(Array(repeating: call, count: 20))
        _ = try await ToolChatEngine(model: model, data: data, executor: tools(FakeExecutor([])), executorRounds: 4)
            .respond(to: "x", context: ChatContext()) { _ in }
        #expect(model.requests.count == 6)
        #expect(model.requests.last?.allowTools == false)
    }

    // MARK: Apple Intelligence

    @Test func onDeviceSaysWhatWouldReachExecutor() {
        let connected = PlannedChatEngine.prompt(question: "Neue Mails?", readings: [], context: ChatContext(), limit: 6_000,
                                                 servicesNote: PlannedChatEngine.servicesNote(executorConnected: true)).0
        #expect(connected.contains("cloud model"))
        let disconnected = PlannedChatEngine.prompt(question: "Neue Mails?", readings: [], context: ChatContext(), limit: 6_000).0
        #expect(disconnected.contains("connecting Executor in Settings"))
    }
}

/// Collects progress steps from any thread.
final class Steps: @unchecked Sendable {
    private let lock = NSLock()
    private var steps: [ChatProgress] = []
    var all: [ChatProgress] { lock.withLock { steps } }
    func add(_ step: ChatProgress) { lock.withLock { steps.append(step) } }
}

/// Asks to confirm one Executor write, then answers with the decision.
struct ConfirmingEngine: ChatEngine {
    func respond(to question: String, context: ChatContext,
                 progress: @escaping @Sendable (ChatProgress) -> Void) async throws -> ChatOutcome {
        let confirmed = await context.confirm?(ChatConfirmation(path: "tools.gmail.sendMessage", summary: "Send Max a mail?",
                                                                details: "{\"to\": \"max\"}")) ?? false
        return .answer(text: confirmed ? "Sent." : "Not sent.", readings: [])
    }
}

@MainActor
@Suite("Executor confirmation card")
struct ExecutorConfirmationCardTests {
    func waitForCard(_ chat: ChatSession) async -> ChatSession.Message? {
        for _ in 0..<200 {
            if let message = chat.messages.last(where: { $0.card != nil }) { return message }
            await Task.yield()
        }
        return nil
    }

    @Test func confirmRunsTheWrite() async throws {
        let chat = ChatSession(apps: { [] }) { ConfirmingEngine() }
        let task = chat.send("Schreib Max eine Mail")
        let card = try #require(await waitForCard(chat))
        #expect(card.card == .confirmExecutor(ChatConfirmation(path: "tools.gmail.sendMessage", summary: "Send Max a mail?",
                                                               details: "{\"to\": \"max\"}")))
        #expect(!card.canBecomeMiniApp)
        chat.confirmExecutor(in: card)
        await task?.value
        #expect(chat.messages.last?.text == "Sent.")
        #expect(chat.messages.allSatisfy { $0.card == nil })
    }

    @Test func cancelDeclinesTheWrite() async throws {
        let chat = ChatSession(apps: { [] }) { ConfirmingEngine() }
        let task = chat.send("Schreib Max eine Mail")
        let card = try #require(await waitForCard(chat))
        chat.cancelCard(in: card)
        chat.confirmExecutor(in: card)
        await task?.value
        #expect(chat.messages.last?.text == "Not sent.")
    }

    @Test func stoppingTheChatDeclinesAWaitingWrite() async throws {
        let chat = ChatSession(apps: { [] }) { ConfirmingEngine() }
        let task = chat.send("Schreib Max eine Mail")
        _ = try #require(await waitForCard(chat))
        chat.cancel()
        await task?.value
        #expect(chat.messages.allSatisfy { $0.card == nil })
        #expect(!chat.isWorking)
    }
}
