import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

/// Records requests and answers with canned responses; no network.
final class FakeHTTP: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [(Int, String)]
    private let headers: [String: String]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [(Int, String)], headers: [String: String] = [:]) {
        self.responses = responses
        self.headers = headers
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = lock.withLock {
            requests.append(request)
            return responses.isEmpty ? (500, "") : responses.removeFirst()
        }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}

enum AIFixtures {
    static let manifestJSON = """
    {"formatVersion": 1, "id": "hello", "name": "Hallo", "symbol": "hand.wave", "tint": "orange", "version": 1,
     "dataBindings": ["date.now"],
     "layout": {"type": "text", "text": "Hallo, heute ist {date.now:weekday}.", "style": "title"},
     "widgets": {"systemSmall": {"type": "text", "text": "{date.now:weekday}", "style": "headline"}}}
    """

    static func schema() throws -> JSONValue {
        try JSONValue.decode(Data(contentsOf: Fixtures.docURL("miniapp.schema.json")))
    }

    static func body(_ request: URLRequest) throws -> JSONValue {
        try JSONValue.decode(request.httpBody ?? Data())
    }

    static func anthropicToolReply(id: String = "toolu_1", input: String = manifestJSON) -> String {
        """
        {"id": "msg_1", "type": "message", "role": "assistant", "model": "claude-sonnet-5-5", "stop_reason": "tool_use",
         "content": [{"type": "thinking", "thinking": "", "signature": "sig"},
                     {"type": "tool_use", "id": "\(id)", "name": "save_miniapp", "input": \(input)}]}
        """
    }

    static func deepSeekReply(_ content: String, finish: String = "stop") throws -> String {
        let message: JSONValue = ["choices": [["index": 0, "finish_reason": .string(finish),
                                               "message": ["role": "assistant", "content": .string(content)]]]]
        return String(decoding: try message.encoded(), as: UTF8.self)
    }
}

struct AIRequestTests {
    let conversation = AIConversation(system: "SYSTEM", turns: [.user("Ein Wasserzähler")])

    @Test func anthropicRequestUsesTheMessagesAPIWithTheSchemaAsTool() throws {
        let provider = AnthropicProvider(apiKey: "sk-ant-test", model: "claude-sonnet-5-5", schema: try AIFixtures.schema())
        let request = try provider.request(for: conversation)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")

        let body = try AIFixtures.body(request)
        #expect(body["model"] == "claude-sonnet-5-5")
        #expect(body["max_tokens"] == 64_000)
        #expect(body["stream"] == true)
        #expect(body["temperature"] == nil)
        #expect(body["tool_choice"] == ["type": "auto"])
        #expect(body["system"] == [["type": "text", "text": "SYSTEM", "cache_control": ["type": "ephemeral"]]])
        #expect(body["messages"] == [["role": "user", "content": "Ein Wasserzähler"]])
        let tool = try #require(body["tools"]?.array?.first)
        #expect(tool["name"] == "save_miniapp")
        let schema = try #require(tool["input_schema"])
        #expect(schema["$schema"] == nil)
        #expect(schema["$id"] == nil)
        #expect(schema["type"] == "object")
        #expect(schema["$defs"]?["node"] != nil)
    }

    @Test func anthropicRepairAnswersTheToolCallAndKeepsTheReplyUnchanged() throws {
        let reply = try AnthropicProvider.reply(from: Data(AIFixtures.anthropicToolReply(id: "toolu_9").utf8))
        let messages = AnthropicProvider.messages(for: [.user("A"), .assistant(reply), .repair("fix it")])
        #expect(messages.count == 3)
        #expect(messages[1]["role"] == "assistant")
        #expect(messages[1]["content"] == reply.content)
        #expect(messages[1]["content"]?.array?.first?["type"] == "thinking")
        #expect(messages[2] == ["role": "user", "content": [[
            "type": "tool_result", "tool_use_id": "toolu_9", "is_error": true, "content": "fix it",
        ]]])
    }

    @Test func anthropicRepairAfterATextReplyIsAUserMessage() {
        let messages = AnthropicProvider.messages(for: [.user("A"), .assistant(AIReply(text: "nope")), .repair("fix it")])
        #expect(messages[1] == ["role": "assistant", "content": [["type": "text", "text": "nope"]]])
        #expect(messages[2] == ["role": "user", "content": "fix it"])
    }

    @Test func deepSeekRequestUsesJSONMode() throws {
        let provider = DeepSeekProvider(apiKey: "sk-ds", model: "deepseek-flash")
        let turns: [AITurn] = [.user("A"), .assistant(AIReply(text: "{}")), .repair("fix it")]
        let request = try provider.request(for: AIConversation(system: "SYSTEM json", turns: turns))
        #expect(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ds")
        let body = try AIFixtures.body(request)
        #expect(body["model"] == "deepseek-flash")
        #expect(body["response_format"] == ["type": "json_object"])
        #expect(body["stream"] == false)
        #expect(body["messages"] == [
            ["role": "system", "content": "SYSTEM json"],
            ["role": "user", "content": "A"],
            ["role": "assistant", "content": "{}"],
            ["role": "user", "content": "fix it"],
        ])
    }

    @Test func connectionTestsUseCheapAuthenticatedRequests() async throws {
        let http = FakeHTTP([(200, "{}"), (200, "{}")])
        try await AnthropicProvider(apiKey: "a", model: "m", schema: [:], http: http).testConnection()
        try await DeepSeekProvider(apiKey: "d", model: "m", http: http).testConnection()
        #expect(http.requests.map { $0.url?.absoluteString } == ["https://api.anthropic.com/v1/models?limit=1", "https://api.deepseek.com/models"])
        #expect(http.requests[0].value(forHTTPHeaderField: "anthropic-version") == AnthropicProvider.apiVersion)
        #expect(http.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer d")
    }

    @Test func httpErrorsBecomeGermanMessages() async throws {
        let http = FakeHTTP([
            (401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
            (429, "{}"),
            (400, #"{"error":{"message":"model not found"}}"#),
            (529, "{}"),
            (402, "{}"),
        ])
        let anthropic = AnthropicProvider(apiKey: "a", model: "m", schema: [:], http: http)
        let deepseek = DeepSeekProvider(apiKey: "d", model: "m", http: http)
        await #expect(throws: AIError.unauthorized(.anthropic)) { try await anthropic.reply(to: conversation) }
        await #expect(throws: AIError.rateLimited(.anthropic)) { try await anthropic.reply(to: conversation) }
        await #expect(throws: AIError.badRequest(.deepseek, "model not found")) { try await deepseek.reply(to: conversation) }
        await #expect(throws: AIError.overloaded(.anthropic)) { try await anthropic.reply(to: conversation) }
        await #expect(throws: AIError.insufficientBalance(.deepseek)) { try await deepseek.reply(to: conversation) }
        #expect(AIError.unauthorized(.anthropic).errorDescription?.contains("401") == true)
        #expect(AIError.from(status: 403, body: Data(), provider: .anthropic) == .forbidden(.anthropic))
        #expect(AIError.forbidden(.anthropic).errorDescription?.contains("403") == true)
        #expect(AIError.forbidden(.anthropic).errorDescription?.contains("401") == false)
        #expect(AIError.missingKey(.deepseek).errorDescription == "Für DeepSeek ist kein API-Schlüssel hinterlegt. Trage ihn unter „KI-Anbieter“ ein.")
    }
}

struct AIResponseTests {
    @Test func anthropicToolUseIsTheManifest() throws {
        let reply = try AnthropicProvider.reply(from: Data(AIFixtures.anthropicToolReply().utf8))
        #expect(reply.toolUseID == "toolu_1")
        let manifest = try ManifestExtractor.manifest(from: reply.text).get()
        #expect(manifest.id == "hello")
        #expect(manifest.version == 1)
        #expect(manifest.widgets.families == [.systemSmall])
    }

    @Test func anthropicMissingDataToolBecomesAMissingDataReply() throws {
        let response: JSONValue = ["stop_reason": "tool_use", "content": [
            ["type": "tool_use", "id": "toolu_2", "name": "report_missing_data",
             "input": ["data": "Wetter", "reason": "Für die Vorhersage.", "suggestedKey": "weather.today.high"]],
        ]]
        let reply = try AnthropicProvider.reply(from: response.encoded())
        #expect(ManifestExtractor.missingData(from: reply.text)
            == MissingData(data: "Wetter", reason: "Für die Vorhersage.", suggestedKey: "weather.today.high"))
        let body = AnthropicProvider(apiKey: "k", model: "m", schema: ["type": "object"])
            .body(for: AIConversation(system: "s", turns: [.user("u")]))
        #expect(body["tools"]?.array?.compactMap { $0["name"]?.string } == ["save_miniapp", "report_missing_data"])
    }

    @Test func anthropicTextReplyIsReadToo() throws {
        let response: JSONValue = ["stop_reason": "end_turn", "content": [
            ["type": "text", "text": .string("Hier ist die Mini-App:\n```json\n\(AIFixtures.manifestJSON)\n```\nViel Spaß!")],
        ]]
        let reply = try AnthropicProvider.reply(from: response.encoded())
        #expect(reply.toolUseID == nil)
        #expect(try ManifestExtractor.manifest(from: reply.text).get().name == "Hallo")
    }

    @Test func anthropicStopReasonsBecomeErrors() throws {
        #expect(throws: AIError.refused) {
            try AnthropicProvider.reply(from: Data(#"{"stop_reason":"refusal","content":[]}"#.utf8))
        }
        #expect(throws: AIError.truncated) {
            try AnthropicProvider.reply(from: Data(#"{"stop_reason":"max_tokens","content":[]}"#.utf8))
        }
        #expect(throws: AIError.unreadableResponse(.anthropic)) {
            try AnthropicProvider.reply(from: Data("<html>".utf8))
        }
    }

    @Test func deepSeekJSONModeContentIsTheManifest() throws {
        let reply = try DeepSeekProvider.reply(from: Data(AIFixtures.deepSeekReply(AIFixtures.manifestJSON).utf8))
        #expect(try ManifestExtractor.manifest(from: reply.text).get().id == "hello")
    }

    @Test func deepSeekBlankOrCutOffContent() throws {
        let blank = try DeepSeekProvider.reply(from: Data(AIFixtures.deepSeekReply("   ").utf8))
        #expect(ManifestExtractor.manifest(from: blank.text) == .failure(.noJSON))
        #expect(throws: AIError.truncated) {
            try DeepSeekProvider.reply(from: Data(AIFixtures.deepSeekReply("{\"formatVersion\"", finish: "length").utf8))
        }
    }
}

struct AnthropicStreamTests {
    static func stream(_ events: [String], stop: String = "tool_use") -> String {
        var lines = [#"event: message_start"#, #"data: {"type":"message_start","message":{"id":"msg_1","content":[],"stop_reason":null}}"#, ""]
        for event in events { lines += ["event: x", "data: \(event)", ""] }
        lines += [#"data: {"type":"message_delta","delta":{"stop_reason":"\#(stop)"}}"#, "", #"data: {"type":"message_stop"}"#, ""]
        return lines.joined(separator: "\n")
    }

    @Test func assemblesThinkingAndToolInputFromDeltas() async throws {
        let half = AIFixtures.manifestJSON.count / 2
        let first = String(AIFixtures.manifestJSON.prefix(half)), second = String(AIFixtures.manifestJSON.dropFirst(half))
        func partial(_ text: String) throws -> String {
            let delta: JSONValue = ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": .string(text)]]
            return String(decoding: try delta.encoded(), as: UTF8.self)
        }
        let body = Self.stream([
            #"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"Plan"}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"sig"}}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_7","name":"save_miniapp","input":{}}}"#,
            try partial(first), try partial(second),
            #"{"type":"content_block_stop","index":1}"#,
        ])
        let http = FakeHTTP([(200, body)], headers: ["Content-Type": "text/event-stream; charset=utf-8"])
        let provider = AnthropicProvider(apiKey: "a", model: "m", schema: [:], http: http)
        let reply = try await provider.reply(to: AIConversation(system: "S", turns: [.user("x")]))
        #expect(reply.toolUseID == "toolu_7")
        #expect(try ManifestExtractor.manifest(from: reply.text).get().id == "hello")
        let content = try #require(reply.content?.array)
        #expect(content[0] == ["type": "thinking", "thinking": "Plan", "signature": "sig"])
        #expect(content[1]["input"]?["id"] == "hello")
    }

    @Test func textRepliesStopReasonsAndErrorEvents() throws {
        let text = try AnthropicProvider.reply(from: AnthropicProvider.message(fromStream: Data(Self.stream([
            #"{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"{\"a\":"}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"1}"}}"#,
        ], stop: "end_turn").utf8)))
        #expect(text.text == #"{"a":1}"#)
        #expect(throws: AIError.truncated) {
            try AnthropicProvider.message(fromStream: Data(Self.stream([
                #"{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"t","name":"save_miniapp","input":{}}}"#,
                #"{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"id\": \"he"}}"#,
            ], stop: "max_tokens").utf8))
        }
        #expect(throws: AIError.overloaded(.anthropic)) {
            try AnthropicProvider.message(fromStream: Data("event: error\ndata: {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\",\"message\":\"Overloaded\"}}\n\n".utf8))
        }
    }
}

struct ServerSentEventTests {
    @Test func parsesFieldsMultilineDataCommentsAndCRLF() {
        let text = ": keep-alive\r\nevent: message\r\ndata: {\"a\":\r\ndata:1}\r\nid: 7\r\n\r\ndata: last"
        #expect(ServerSentEvents.parse(text) == [
            ServerSentEvent(event: "message", data: "{\"a\":\n1}"),
            ServerSentEvent(event: nil, data: "last"),
        ])
        #expect(ServerSentEvents.parse("event: ping\n\n").isEmpty)
    }
}

struct ManifestExtractorTests {
    @Test func readsJSONBetweenProseAndBracesInStrings() throws {
        let noisy = """
        Sure! {not json} Here it is: {"formatVersion": 1, "id": "brace", "name": "Klammer } {", "symbol": "star",
        "tint": "blue", "version": 1, "layout": {"type": "text", "text": "{{literal}}"}} Hope that helps.
        """
        let manifest = try ManifestExtractor.manifest(from: noisy).get()
        #expect(manifest.id == "brace")
        #expect(manifest.name == "Klammer } {")
    }

    @Test func unwrapsAManifestKey() throws {
        let wrapped = #"{"manifest": \#(AIFixtures.manifestJSON)}"#
        #expect(try ManifestExtractor.manifest(from: wrapped).get().id == "hello")
    }

    @Test func prefersTheFencedBlock() throws {
        let text = "Example {\"a\": 1}\n```json\n\(AIFixtures.manifestJSON)\n```"
        #expect(try ManifestExtractor.manifest(from: text).get().id == "hello")
    }

    @Test func reportsWhatIsMissing() {
        #expect(ManifestExtractor.manifest(from: "Keine Ahnung.") == .failure(.noJSON))
        let missing = ManifestExtractor.manifest(from: #"{"formatVersion": 1, "id": "x", "name": "X", "symbol": "star", "version": 1}"#)
        #expect(missing == .failure(.notAManifest("missing required field \"layout\"")))
    }
}
