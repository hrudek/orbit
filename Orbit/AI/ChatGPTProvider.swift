import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The ChatGPT subscription through Codex's backend (`chatgpt.com/backend-api/codex/responses`): the Responses API,
/// stateless (`store: false`) and streamed, with the account id header Codex sends. Orbit identifies itself the way
/// Pi does (badlogic/pi-mono `packages/ai/src/api/openai-codex-responses.ts`): its own `originator` and `User-Agent`,
/// `session-id` for prompt-cache affinity, and the system prompt as a leading developer item rather than top-level
/// `instructions`. Generation reads the reply text as the manifest, like DeepSeek; the chat uses function calling.
struct ChatGPTProvider: AIProvider {
    static let baseURL = URL(string: "https://chatgpt.com/backend-api/codex")!
    static let originator = "orbit"
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "orbit/\(version) (iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion))"
    }
    /// The models endpoint only lists models a Codex client of at least this version may use.
    static let clientVersion = "0.177.0"
    /// The models Codex lists when the models endpoint cannot be read.
    static let fallbackModels = [
        AIModelInfo(id: "gpt-6.3-astra", displayName: "GPT-6.3-Astra"),
        AIModelInfo(id: "gpt-6.2-sol", displayName: "GPT-6.2-Sol"),
        AIModelInfo(id: "gpt-6.1-terra", displayName: "GPT-6.1 Terra"),
        AIModelInfo(id: "gpt-6-luna", displayName: "GPT-6-Luna"),
        AIModelInfo(id: "gpt-5.5", displayName: "GPT-5.5"),
    ]

    var session: ChatGPTSession
    var model: String
    var http: any HTTPClient = URLSessionHTTPClient()
    /// One per provider, so the rounds of one chat answer or one generation share the prompt cache.
    var sessionID = UUID().uuidString.lowercased()

    func reply(to conversation: AIConversation) async throws -> AIReply {
        let output = try await stream(body(for: conversation), timeout: 300)
        return AIReply(text: output.text)
    }

    func testConnection() async throws {
        _ = try Self.models(from: try await fetchModels())
    }

    func body(for conversation: AIConversation) -> JSONValue {
        let input: [JSONValue] = conversation.turns.map { turn in
            switch turn {
            case .user(let text), .repair(let text): Self.message("user", text)
            case .assistant(let reply): Self.message("assistant", reply.text)
            }
        }
        return baseBody(system: conversation.system, input: input)
    }

    func baseBody(system: String, input: [JSONValue]) -> JSONValue {
        [
            "model": .string(model),
            "input": .array([Self.message("developer", system)] + input),
            "store": false,
            "stream": true,
            "include": ["reasoning.encrypted_content"],
            "prompt_cache_key": .string(sessionID),
        ]
    }

    static func message(_ role: String, _ text: String) -> JSONValue {
        ["type": "message", "role": .string(role),
         "content": [["type": .string(role == "assistant" ? "output_text" : "input_text"), "text": .string(text)]]]
    }

    func request(_ url: URL, credentials: ChatGPTCredentials, body: JSONValue?) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(credentials.accountID, forHTTPHeaderField: "chatgpt-account-id")
        request.setValue(Self.originator, forHTTPHeaderField: "originator")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpMethod = "POST"
            request.setValue("responses=experimental", forHTTPHeaderField: "OpenAI-Beta")
            request.setValue(sessionID, forHTTPHeaderField: "session-id")
            request.setValue(sessionID, forHTTPHeaderField: "x-client-request-id")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try body.encoded()
        }
        return request
    }

    /// Sends with the current login; one 401 refreshes the tokens and retries.
    func send(_ make: (ChatGPTCredentials) throws -> URLRequest) async throws -> Data {
        var credentials = try await session.credentials()
        var (data, response) = try await http.send(make(credentials))
        if response.statusCode == 401 {
            credentials = try await session.refresh(stale: credentials)
            (data, response) = try await http.send(make(credentials))
        }
        guard response.statusCode == 200 else { throw Self.error(status: response.statusCode, body: data) }
        return data
    }

    func stream(_ json: JSONValue, timeout: TimeInterval) async throws -> ChatGPTOutput {
        let data = try await send { credentials in
            var request = try request(Self.baseURL.appending(path: "responses"), credentials: credentials, body: json)
            request.timeoutInterval = timeout
            return request
        }
        return try ChatGPTOutput(stream: String(decoding: data, as: UTF8.self))
    }

    /// ChatGPT answers `{"error": {"code"|"type", "message", "resets_at"}}` or `{"detail": "…"}`.
    static func error(status: Int, body: Data) -> AIError {
        let json = try? JSONValue.decode(body)
        let error = json?["error"]
        let code = (error?["code"]?.string ?? error?["type"]?.string ?? "").lowercased()
        if status == 429 || ["usage_limit_reached", "usage_not_included", "rate_limit_exceeded"].contains(code) {
            return .usageLimit(resetsAt: error?["resets_at"]?.int.map { Date(timeIntervalSince1970: TimeInterval($0)) })
        }
        if (400..<500).contains(status), ![401, 402, 403].contains(status),
           let message = error?["message"]?.string ?? json?["detail"]?.string {
            return .badRequest(.chatgpt, message)
        }
        return AIError.from(status: status, body: body, provider: .chatgpt)
    }
}

/// What one streamed response produced: the finished output items in order.
struct ChatGPTOutput: Equatable {
    var items: [JSONValue]

    /// Reads `response.output_item.done` events; `response.completed` supplies the items when none arrived.
    /// A failed or cut-off response throws.
    init(stream text: String) throws {
        var items: [JSONValue] = []
        var final: JSONValue?
        for event in ServerSentEvents.parse(text) {
            guard let json = try? JSONValue.decode(Data(event.data.utf8)) else { continue }
            switch json["type"]?.string ?? event.event {
            case "response.output_item.done":
                if let item = json["item"] { items.append(item) }
            case "response.completed", "response.incomplete":
                final = json["response"]
            case "response.failed":
                throw Self.failure(json["response"]?["error"])
            case "error":
                throw Self.failure(json["error"] ?? json)
            default:
                break
            }
        }
        guard let final else { throw AIError.unreadableResponse(.chatgpt) }
        self.items = items.isEmpty ? final["output"]?.array ?? [] : items
        if final["status"]?.string == "incomplete", self.text.isEmpty, calls.isEmpty {
            throw final["incomplete_details"]?["reason"]?.string == "content_filter" ? AIError.refused : AIError.truncated
        }
        if self.text.isEmpty, calls.isEmpty, self.items.contains(where: Self.isRefusal) { throw AIError.refused }
    }

    var text: String {
        items.filter { $0["type"]?.string == "message" }
            .flatMap { $0["content"]?.array ?? [] }
            .filter { $0["type"]?.string == "output_text" }
            .compactMap { $0["text"]?.string }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var calls: [ChatToolCall] {
        items.filter { $0["type"]?.string == "function_call" }.compactMap { item in
            guard let id = item["call_id"]?.string, let name = item["name"]?.string else { return nil }
            let arguments = item["arguments"]?.string.flatMap { try? JSONValue.decode(Data($0.utf8)) } ?? [:]
            return ChatToolCall(id: id, name: name, arguments: arguments)
        }
    }

    private static func isRefusal(_ item: JSONValue) -> Bool {
        item["content"]?.array?.contains { $0["type"]?.string == "refusal" } == true
    }

    private static func failure(_ error: JSONValue?) -> AIError {
        let code = (error?["code"]?.string ?? error?["type"]?.string ?? "").lowercased()
        if ["usage_limit_reached", "usage_not_included", "rate_limit_exceeded"].contains(code) {
            return .usageLimit(resetsAt: error?["resets_at"]?.int.map { Date(timeIntervalSince1970: TimeInterval($0)) })
        }
        if code == "context_length_exceeded" { return .contextTooLong }
        return .badRequest(.chatgpt, error?["message"]?.string ?? "Die Antwort ist fehlgeschlagen.")
    }
}

// MARK: Chat

/// Function calling in the Responses API: `function_call` items answered by `function_call_output` items.
/// The reply's output items (reasoning included, encrypted) go back unchanged, without their ids, which a
/// stateless request cannot reference.
extension ChatGPTProvider: ChatModel {
    func respond(_ request: ChatModelRequest) async throws -> ChatModelReply {
        let output = try await stream(chatBody(for: request), timeout: 120)
        return ChatModelReply(text: output.text, calls: output.calls, content: .array(output.items))
    }

    func chatBody(for request: ChatModelRequest) -> JSONValue {
        var input: [JSONValue] = request.context.isEmpty ? [] : [Self.message("developer", request.context)]
        for item in request.items {
            switch item {
            case .user(let text):
                input.append(Self.message("user", text))
            case .assistant(let reply):
                if let items = reply.content?.array {
                    input += items.map(Self.withoutID)
                } else {
                    if !reply.text.isEmpty { input.append(Self.message("assistant", reply.text)) }
                    input += reply.calls.map { call in
                        let arguments = (try? call.arguments.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                        return ["type": "function_call", "call_id": .string(call.id), "name": .string(call.name),
                                "arguments": .string(arguments)]
                    }
                }
            case .toolOutputs(let outputs):
                input += outputs.map { ["type": "function_call_output", "call_id": .string($0.callID), "output": .string($0.content)] }
            }
        }
        guard case .object(var body) = baseBody(system: request.system, input: input) else { return [:] }
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map {
                ["type": "function", "name": .string($0.name), "description": .string($0.description),
                 "parameters": $0.parameters, "strict": false]
            })
            body["tool_choice"] = request.allowTools ? "auto" : "none"
            body["parallel_tool_calls"] = false
        }
        return .object(body)
    }

    static func withoutID(_ item: JSONValue) -> JSONValue {
        guard case .object(var object) = item else { return item }
        object["id"] = nil
        return .object(object)
    }
}

// MARK: Models

extension ChatGPTProvider: AIModelListing {
    /// `GET /models?client_version=…`: the models this account's plan may use, in Codex's order.
    func models() async throws -> [AIModelInfo] {
        let data: Data
        do {
            data = try await fetchModels()
        } catch AIError.badRequest, AIError.server {
            return Self.fallbackModels
        }
        return (try? Self.models(from: data)).flatMap { $0.isEmpty ? nil : $0 } ?? Self.fallbackModels
    }

    func fetchModels() async throws -> Data {
        let url = Self.baseURL.appending(path: "models").appending(queryItems: [URLQueryItem(name: "client_version", value: Self.clientVersion)])
        return try await send { try request(url, credentials: $0, body: nil) }
    }

    /// Listed models only (`visibility: "list"`), by `priority`.
    static func models(from data: Data) throws -> [AIModelInfo] {
        guard let entries = (try? JSONValue.decode(data))?["models"]?.array else { throw AIError.unreadableResponse(.chatgpt) }
        return entries.filter { ($0["visibility"]?.string ?? "list") == "list" }
            .sorted { ($0["priority"]?.int ?? .max) < ($1["priority"]?.int ?? .max) }
            .compactMap { entry in
                guard let slug = entry["slug"]?.string, !slug.isEmpty else { return nil }
                return AIModelInfo(id: slug, displayName: entry["display_name"]?.string ?? slug)
            }
    }
}
