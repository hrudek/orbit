import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

enum ChatGPTFixtures {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// An unsigned JWT with these claims; the app only reads the payload.
    static func jwt(_ claims: JSONValue) throws -> String {
        let payload = try claims.encoded().base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJub25lIn0.\(payload).sig"
    }

    static func accessToken(account: String = "acct_1", plan: String = "plus") throws -> String {
        try jwt(["exp": .int(Int(now.timeIntervalSince1970) + 3600),
                 ChatGPTAuth.authClaim: ["chatgpt_account_id": .string(account), "chatgpt_plan_type": .string(plan)]])
    }

    static func tokenResponse(access: String, refresh: String? = "refresh_2", expiresIn: Int = 3600) throws -> String {
        var json: [String: JSONValue] = ["access_token": .string(access), "expires_in": .int(expiresIn),
                                         "id_token": .string(try jwt(["email": "ich@example.com"]))]
        if let refresh { json["refresh_token"] = .string(refresh) }
        return String(decoding: try JSONValue.object(json).encoded(), as: UTF8.self)
    }

    static func credentials(access: String = "old_access", expiresAt: Date = now.addingTimeInterval(3600)) -> ChatGPTCredentials {
        ChatGPTCredentials(accessToken: access, refreshToken: "refresh_1", accountID: "acct_1", expiresAt: expiresAt)
    }

    static func session(_ http: FakeHTTP, stored: ChatGPTCredentials?) throws -> ChatGPTSession {
        let session = ChatGPTSession(keys: FakeKeyStore(), http: http, now: { now }, gate: ChatGPTRefreshGate())
        if let stored { try session.save(stored) }
        return session
    }

    static func sse(_ events: [JSONValue]) throws -> String {
        try events.map { "event: \($0["type"]?.string ?? "")\ndata: \(String(decoding: try $0.encoded(), as: UTF8.self))\n\n" }.joined()
    }

    static func completed(_ items: [JSONValue], status: String = "completed") throws -> String {
        try sse(items.map { ["type": "response.output_item.done", "item": $0] }
            + [["type": "response.completed", "response": ["status": .string(status), "output": []]]])
    }
}

struct ChatGPTLoginTests {
    @Test func deviceCodeRequestSendsTheCodexClientID() throws {
        let request = try ChatGPTAuth.userCodeRequest()
        #expect(request.url?.absoluteString == "https://auth.openai.com/api/accounts/deviceauth/usercode")
        #expect(request.httpMethod == "POST")
        #expect(try AIFixtures.body(request) == ["client_id": "app_EMoamEEZ73f0CkXaXp7hrann"])
    }

    @Test func deviceCodeReadsTheIntervalAsStringOrNumber() throws {
        let text = try ChatGPTAuth.deviceCode(from: Data(#"{"device_auth_id":"dev_1","user_code":"ABCD-1234","interval":"7"}"#.utf8))
        #expect(text == ChatGPTDeviceCode(deviceAuthID: "dev_1", userCode: "ABCD-1234", interval: 7))
        let number = try ChatGPTAuth.deviceCode(from: Data(#"{"device_auth_id":"dev_1","usercode":"X","interval":3}"#.utf8))
        #expect(number.interval == 3)
    }

    @Test func pollTreats403And404AsPending() throws {
        #expect(try ChatGPTAuth.pollResult(status: 403, data: Data()) == .pending)
        #expect(try ChatGPTAuth.pollResult(status: 404, data: Data("{}".utf8)) == .pending)
        #expect(try ChatGPTAuth.pollResult(status: 400, data: Data(#"{"error":"slow_down"}"#.utf8)) == .slowDown)
        #expect(throws: ChatGPTAuthError.rejected(500)) { try ChatGPTAuth.pollResult(status: 500, data: Data()) }
    }

    @Test func exchangeIsFormEncodedWithTheServerVerifier() throws {
        let request = ChatGPTAuth.exchangeRequest(code: "auth code", verifier: "ver+1")
        #expect(request.url == ChatGPTAuth.tokenURL)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        #expect(body == "grant_type=authorization_code&code=auth%20code&redirect_uri=https%3A%2F%2Fauth.openai.com%2Fdeviceauth%2Fcallback&client_id=app_EMoamEEZ73f0CkXaXp7hrann&code_verifier=ver%2B1")
    }

    @Test func loginPollsUntilConfirmedThenExchanges() async throws {
        let access = try ChatGPTFixtures.accessToken(account: "acct_9", plan: "pro")
        let http = FakeHTTP([
            (200, #"{"device_auth_id":"dev_1","user_code":"ABCD","interval":"2"}"#),
            (403, #"{"error":{"code":"deviceauth_authorization_pending"}}"#),
            (200, #"{"authorization_code":"code_1","code_challenge":"c","code_verifier":"v"}"#),
            (200, try ChatGPTFixtures.tokenResponse(access: access)),
        ])
        let slept = SleepLog()
        let login = ChatGPTDeviceLogin(http: http, now: { ChatGPTFixtures.now }, sleep: { await slept.add($0) })
        let code = try await login.start()
        let credentials = try await login.complete(code)

        #expect(credentials.accessToken == access)
        #expect(credentials.refreshToken == "refresh_2")
        #expect(credentials.accountID == "acct_9")
        #expect(credentials.plan == "pro")
        #expect(credentials.email == "ich@example.com")
        #expect(credentials.expiresAt == ChatGPTFixtures.now.addingTimeInterval(3600))
        #expect(await slept.seconds == [2])
        #expect(try AIFixtures.body(http.requests[1]) == ["device_auth_id": "dev_1", "user_code": "ABCD"])
        #expect(String(decoding: http.requests[3].httpBody ?? Data(), as: UTF8.self).contains("code=code_1"))
    }

    @Test func loginGivesUpAfterFifteenMinutes() async throws {
        let http = FakeHTTP(Array(repeating: (403, ""), count: 200))
        let clock = TestClock()
        let login = ChatGPTDeviceLogin(http: http, now: { clock.now }, sleep: { clock.advance($0) })
        await #expect(throws: ChatGPTAuthError.timedOut) {
            try await login.complete(ChatGPTDeviceCode(deviceAuthID: "d", userCode: "c", interval: 10))
        }
        #expect(http.requests.count == 90)
    }

    @Test func suspensionCountsAgainstTheDeadline() async throws {
        let http = FakeHTTP(Array(repeating: (403, ""), count: 10))
        let clock = TestClock()
        let login = ChatGPTDeviceLogin(http: http, now: { clock.now }, sleep: { _ in clock.advance(20 * 60) })
        await #expect(throws: ChatGPTAuthError.timedOut) {
            try await login.complete(ChatGPTDeviceCode(deviceAuthID: "d", userCode: "c", interval: 5))
        }
        #expect(http.requests.count == 1)
    }

    @Test(arguments: [URLError.Code.networkConnectionLost, .timedOut, .notConnectedToInternet, .dataNotAllowed, .cancelled])
    func droppedConnectionsAreRetried(_ code: URLError.Code) {
        #expect(ChatGPTDeviceLogin.isTransient(URLError(code)))
    }

    @Test func otherErrorsAreFatal() {
        #expect(!ChatGPTDeviceLogin.isTransient(URLError(.badURL)))
        #expect(!ChatGPTDeviceLogin.isTransient(URLError(.userAuthenticationRequired)))
        #expect(!ChatGPTDeviceLogin.isTransient(ChatGPTAuthError.rejected(500)))
    }

    @Test func cancellingTheLoginIsNotRetried() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return ChatGPTDeviceLogin.isTransient(URLError(.cancelled))
        }
        #expect(await task.value == false)
    }

    @Test func aConnectionLostWhileSuspendedKeepsPolling() async throws {
        let http = ScriptedResults([
            .failure(URLError(.networkConnectionLost)),
            .success((403, "")),
            .failure(URLError(.notConnectedToInternet)),
            .success((200, #"{"authorization_code":"code_1","code_verifier":"v"}"#)),
            .failure(URLError(.networkConnectionLost)),
            .success((200, try ChatGPTFixtures.tokenResponse(access: try ChatGPTFixtures.accessToken()))),
        ])
        let clock = TestClock()
        let login = ChatGPTDeviceLogin(http: http, now: { clock.now }, sleep: { clock.advance($0) })
        let credentials = try await login.complete(ChatGPTDeviceCode(deviceAuthID: "d", userCode: "c", interval: 5))
        #expect(credentials.accountID == "acct_1")
        #expect(http.count == 6)
    }

    @Test func aRealFailureEndsTheLoginAsANetworkError() async throws {
        let error = URLError(.badServerResponse)
        let http = ScriptedResults([.failure(error)])
        let login = ChatGPTDeviceLogin(http: http, sleep: { _ in })
        await #expect(throws: AIError.network(error.localizedDescription)) {
            try await login.complete(ChatGPTDeviceCode(deviceAuthID: "d", userCode: "c", interval: 5))
        }
    }

    @Test func beingOfflineAtTheStartIsANetworkError() async throws {
        let error = URLError(.notConnectedToInternet)
        let login = ChatGPTDeviceLogin(http: ScriptedResults([.failure(error)]), sleep: { _ in })
        await #expect(throws: AIError.network(error.localizedDescription)) { try await login.start() }
    }

    @Test func theLastFailedExchangeIsANetworkError() async throws {
        let lost = URLError(.networkConnectionLost)
        let http = ScriptedResults([.success((200, #"{"authorization_code":"a","code_verifier":"v"}"#)),
                                    .failure(lost), .failure(lost), .failure(lost)])
        let login = ChatGPTDeviceLogin(http: http, sleep: { _ in })
        await #expect(throws: AIError.network(lost.localizedDescription)) {
            try await login.complete(ChatGPTDeviceCode(deviceAuthID: "d", userCode: "c", interval: 5))
        }
        #expect(http.count == 4)
    }

    @Test func cancellingDuringARequestIsACancellation() async throws {
        let http = ScriptedResults([.failure(URLError(.cancelled))])
        let login = ChatGPTDeviceLogin(http: http, sleep: { _ in })
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await login.complete(ChatGPTDeviceCode(deviceAuthID: "d", userCode: "c", interval: 5))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func pokingTheWakerEndsTheWaitAtOnce() async throws {
        let waker = ChatGPTPollWaker()
        let steps = SleepLog()
        waker.poke()
        try await waker.sleep(30) { await steps.add(1) }
        #expect(await steps.seconds.isEmpty)
        try await waker.sleep(3) { await steps.add(1) }
        #expect(await steps.seconds.count == 3)
    }

    @Test func tokenWithoutAccountIsRejected() throws {
        let access = try ChatGPTFixtures.jwt(["exp": 1])
        #expect(throws: ChatGPTAuthError.missingAccount) {
            try ChatGPTAuth.credentials(from: Data(try ChatGPTFixtures.tokenResponse(access: access).utf8), now: .now)
        }
    }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = ChatGPTFixtures.now
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: Int) { lock.withLock { current += TimeInterval(seconds) } }
}

/// Answers or throws in order, like a connection iOS drops while Orbit is suspended.
final class ScriptedResults: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [Result<(Int, String), URLError>]
    private(set) var count = 0

    init(_ results: [Result<(Int, String), URLError>]) { self.results = results }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let next = lock.withLock {
            count += 1
            return results.isEmpty ? .success((500, "")) : results.removeFirst()
        }
        let (status, body) = try next.get()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

actor SleepLog {
    var seconds: [Int] = []
    func add(_ value: Int) { seconds.append(value) }
}

struct ChatGPTSessionTests {
    @Test func freshTokensAreUsedWithoutARefresh() async throws {
        let http = FakeHTTP([])
        let session = try ChatGPTFixtures.session(http, stored: ChatGPTFixtures.credentials())
        #expect(try await session.credentials().accessToken == "old_access")
        #expect(http.requests.isEmpty)
    }

    @Test func expiringTokensAreRefreshedAndStored() async throws {
        let access = try ChatGPTFixtures.accessToken()
        let http = FakeHTTP([(200, try ChatGPTFixtures.tokenResponse(access: access, refresh: nil))])
        let session = try ChatGPTFixtures.session(http, stored: ChatGPTFixtures.credentials(expiresAt: ChatGPTFixtures.now.addingTimeInterval(30)))
        let refreshed = try await session.credentials()

        #expect(refreshed.accessToken == access)
        #expect(refreshed.refreshToken == "refresh_1")
        #expect(session.stored() == refreshed)
        #expect(http.requests[0].value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(try AIFixtures.body(http.requests[0]) == ["client_id": "app_EMoamEEZ73f0CkXaXp7hrann",
                                                          "grant_type": "refresh_token", "refresh_token": "refresh_1"])
    }

    @Test func aDeadRefreshTokenSignsOut() async throws {
        let http = FakeHTTP([(400, #"{"error":{"code":"refresh_token_reused"}}"#)])
        let session = try ChatGPTFixtures.session(http, stored: ChatGPTFixtures.credentials(expiresAt: ChatGPTFixtures.now))
        await #expect(throws: AIError.unauthorized(.chatgpt)) { try await session.credentials() }
        #expect(session.stored() == nil)
    }

    @Test func aServerErrorKeepsTheLogin() async throws {
        let http = FakeHTTP([(502, "")])
        let session = try ChatGPTFixtures.session(http, stored: ChatGPTFixtures.credentials(expiresAt: ChatGPTFixtures.now))
        await #expect(throws: AIError.server(.chatgpt, 502)) { try await session.credentials() }
        #expect(session.stored() != nil)
    }

    @Test func withoutLoginTheProviderAsksToSignIn() async throws {
        let session = try ChatGPTFixtures.session(FakeHTTP([]), stored: nil)
        await #expect(throws: AIError.missingKey(.chatgpt)) { try await session.credentials() }
    }
}

struct ChatGPTProviderTests {
    func provider(_ http: FakeHTTP, stored: ChatGPTCredentials = ChatGPTFixtures.credentials()) throws -> ChatGPTProvider {
        ChatGPTProvider(session: try ChatGPTFixtures.session(http, stored: stored), model: "gpt-6.1-terra", http: http)
    }

    static let message: JSONValue = ["id": "msg_1", "type": "message", "role": "assistant",
                                     "content": [["type": "output_text", "text": "{\"formatVersion\": 1}"]]]

    @Test func generationSendsAStatelessStreamedResponsesRequest() async throws {
        let http = FakeHTTP([(200, try ChatGPTFixtures.completed([Self.message]))])
        let reply = try await provider(http).reply(to: AIConversation(system: "SYSTEM", turns: [
            .user("Ein Zähler"), .assistant(AIReply(text: "draft")), .repair("Fehler"),
        ]))

        #expect(reply.text == "{\"formatVersion\": 1}")
        let request = http.requests[0]
        #expect(request.url?.absoluteString == "https://chatgpt.com/backend-api/codex/responses")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer old_access")
        #expect(request.value(forHTTPHeaderField: "chatgpt-account-id") == "acct_1")
        #expect(request.value(forHTTPHeaderField: "originator") == "orbit")
        #expect(request.value(forHTTPHeaderField: "OpenAI-Beta") == "responses=experimental")
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("orbit/") == true)
        let session = try #require(request.value(forHTTPHeaderField: "session-id"))
        #expect(request.value(forHTTPHeaderField: "x-client-request-id") == session)
        let body = try AIFixtures.body(request)
        #expect(body["model"] == "gpt-6.1-terra")
        #expect(body["instructions"] == nil)
        #expect(body["prompt_cache_key"] == .string(session))
        #expect(body["store"] == false)
        #expect(body["stream"] == true)
        let input = body["input"]?.array ?? []
        #expect(input.map { $0["role"] } == ["developer", "user", "assistant", "user"])
        #expect(input[0]["content"]?.array?.first?["text"] == "SYSTEM")
        #expect(input[2]["content"]?.array?.first?["type"] == "output_text")
        #expect(body["tools"] == nil)
    }

    @Test func a401RefreshesOnceAndRetries() async throws {
        let access = try ChatGPTFixtures.accessToken()
        let http = FakeHTTP([
            (401, #"{"detail":"Unauthorized"}"#),
            (200, try ChatGPTFixtures.tokenResponse(access: access)),
            (200, try ChatGPTFixtures.completed([Self.message])),
        ])
        _ = try await provider(http).reply(to: AIConversation(system: "S", turns: [.user("x")]))
        #expect(http.requests.count == 3)
        #expect(http.requests[2].value(forHTTPHeaderField: "Authorization") == "Bearer \(access)")
    }

    @Test func aSecond401AsksToSignInAgain() async throws {
        let http = FakeHTTP([(401, ""), (200, try ChatGPTFixtures.tokenResponse(access: try ChatGPTFixtures.accessToken())), (401, "")])
        await #expect(throws: AIError.unauthorized(.chatgpt)) {
            try await provider(http).reply(to: AIConversation(system: "S", turns: [.user("x")]))
        }
    }

    @Test func usageLimitsAreReadable() async throws {
        let http = FakeHTTP([(429, #"{"error":{"type":"usage_limit_reached","plan_type":"plus","resets_at":1800003600}}"#)])
        let expected = AIError.usageLimit(resetsAt: Date(timeIntervalSince1970: 1_800_003_600))
        await #expect(throws: expected) {
            try await provider(http).reply(to: AIConversation(system: "S", turns: [.user("x")]))
        }
        #expect(expected.errorDescription?.contains("Nutzungslimit") == true)
    }

    @Test func badRequestsShowTheirDetail() {
        #expect(ChatGPTProvider.error(status: 400, body: Data(#"{"detail":"Unsupported model"}"#.utf8)) == .badRequest(.chatgpt, "Unsupported model"))
    }

    @Test func chatMapsToolsAndToolResultsToFunctionCalls() throws {
        let tool = ChatTool(name: "read_data", description: "Reads data", parameters: ["type": "object"])
        let call = ChatToolCall(id: "call_1", name: "read_data", arguments: ["keys": ["steps"]])
        let body = try provider(FakeHTTP([])).chatBody(for: ChatModelRequest(system: "SYS", context: "Heute", items: [
            .user("Wie viele Schritte?"),
            .assistant(ChatModelReply(text: "", calls: [call])),
            .toolOutputs([ChatToolOutput(callID: "call_1", name: "read_data", content: "6843")]),
        ], tools: [tool]))

        let input = body["input"]?.array ?? []
        #expect(input.map { $0["type"] } == ["message", "message", "message", "function_call", "function_call_output"])
        #expect(input.prefix(2).map { $0["role"] } == ["developer", "developer"])
        #expect(input[3]["call_id"] == "call_1")
        #expect(input[3]["arguments"] == #"{"keys":["steps"]}"#)
        #expect(input[4]["output"] == "6843")
        #expect(body["tools"] == [["type": "function", "name": "read_data", "description": "Reads data",
                                  "parameters": ["type": "object"], "strict": false]])
        #expect(body["tool_choice"] == "auto")
        #expect(body["include"] == ["reasoning.encrypted_content"])
    }

    @Test func chatReplyKeepsOutputItemsWithoutIDsForTheNextRound() async throws {
        let reasoning: JSONValue = ["id": "rs_1", "type": "reasoning", "encrypted_content": "enc", "summary": []]
        let call: JSONValue = ["id": "fc_1", "type": "function_call", "call_id": "call_7", "name": "read_data",
                               "arguments": #"{"keys":["steps"]}"#]
        let http = FakeHTTP([(200, try ChatGPTFixtures.completed([reasoning, call]))])
        let model = try provider(http)
        let reply = try await model.respond(ChatModelRequest(system: "S", items: [.user("x")]))

        #expect(reply.calls == [ChatToolCall(id: "call_7", name: "read_data", arguments: ["keys": ["steps"]])])
        let next = model.chatBody(for: ChatModelRequest(system: "S", items: [.user("x"), .assistant(reply)]))
        let resent = next["input"]?.array?.dropFirst(2) ?? []
        #expect(resent.map { $0["type"] } == ["reasoning", "function_call"])
        #expect(resent.allSatisfy { $0["id"] == nil })
        #expect(resent.first?["encrypted_content"] == "enc")
    }

    @Test func streamFailuresBecomeErrors() throws {
        let failed = try ChatGPTFixtures.sse([["type": "response.failed", "response": [
            "status": "failed", "error": ["code": "usage_limit_reached", "message": "limit"]]]])
        #expect(throws: AIError.usageLimit(resetsAt: nil)) { try ChatGPTOutput(stream: failed) }
        let cut = try ChatGPTFixtures.sse([["type": "response.incomplete", "response": [
            "status": "incomplete", "incomplete_details": ["reason": "max_output_tokens"], "output": []]]])
        #expect(throws: AIError.truncated) { try ChatGPTOutput(stream: cut) }
        #expect(throws: AIError.unreadableResponse(.chatgpt)) { try ChatGPTOutput(stream: "") }
    }

    @Test func completedOutputIsUsedWhenNoItemEventsArrive() throws {
        let stream = try ChatGPTFixtures.sse([["type": "response.completed", "response": ["status": "completed", "output": [Self.message]]]])
        #expect(try ChatGPTOutput(stream: stream).text == "{\"formatVersion\": 1}")
    }

    @Test func modelsAreTheListedOnesByPriority() throws {
        let data = Data(#"{"models":[{"slug":"b","display_name":"B","visibility":"list","priority":2},{"slug":"hidden","visibility":"hide","priority":0},{"slug":"a","display_name":"A","visibility":"list","priority":1}]}"#.utf8)
        #expect(try ChatGPTProvider.models(from: data).map(\.id) == ["a", "b"])
    }

    @Test func modelListRequestCarriesTheClientVersion() async throws {
        let http = FakeHTTP([(200, #"{"models":[{"slug":"gpt-6.1-terra","display_name":"GPT-6.1 Terra","visibility":"list","priority":1}]}"#)])
        let models = try await provider(http).models()
        #expect(models == [AIModelInfo(id: "gpt-6.1-terra", displayName: "GPT-6.1 Terra")])
        #expect(http.requests[0].url?.absoluteString == "https://chatgpt.com/backend-api/codex/models?client_version=0.177.0")
        #expect(http.requests[0].httpMethod == "GET")
    }

    @Test func connectionTestFailsWhenTheBackendIsDown() async throws {
        let model = try provider(FakeHTTP([(502, ""), (502, "")]))
        await #expect(throws: AIError.server(.chatgpt, 502)) { try await model.testConnection() }
        #expect(try await model.models() == ChatGPTProvider.fallbackModels)
    }

    @Test func aSignedInAccountCountsAsConfigured() throws {
        let keys = FakeKeyStore()
        let factory = AIProviderFactory(keys: keys, schema: [:], onDevice: UnavailableOnDeviceModel())
        #expect(!factory.hasKey(.chatgpt))
        try ChatGPTSession(keys: keys).save(ChatGPTFixtures.credentials())
        #expect(factory.hasKey(.chatgpt))
        #expect(try factory.resolve(.chatgpt).get() == .chatgpt)
    }
}
