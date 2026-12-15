import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Claude via the Messages API. The manifest schema is the input schema of a `save_miniapp` tool,
/// `report_missing_data` answers a request no data key covers; current Claude models reject forced
/// tool choice, so the prompt asks for a call and a text reply is still read as a manifest. The reply streams, so a large `max_tokens` (thinking counts
/// against it) cannot run into an idle timeout; the stream is read whole and assembled.
struct AnthropicProvider: AIProvider {
    static let baseURL = URL(string: "https://api.anthropic.com/v1")!
    static let apiVersion = "2026-10-21"
    static let toolName = "save_miniapp"
    static let missingDataToolName = "report_missing_data"
    static let handOffToolName = "hand_off_to_coding_agent"
    static let maxTokens = 64_000

    var apiKey: String
    var model: String
    /// The manifest JSON Schema, used as the tool's input schema.
    var schema: JSONValue
    var http: any HTTPClient = URLSessionHTTPClient()

    func reply(to conversation: AIConversation) async throws -> AIReply {
        let (data, response) = try await http.send(request(for: conversation))
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .anthropic) }
        if ServerSentEvents.isEventStream(response) {
            return try Self.reply(from: Self.message(fromStream: data))
        }
        return try Self.reply(from: data)
    }

    func testConnection() async throws {
        var request = URLRequest(url: Self.baseURL.appending(path: "models").appending(queryItems: [URLQueryItem(name: "limit", value: "1")]))
        addHeaders(to: &request)
        let (data, response) = try await http.send(request)
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .anthropic) }
    }

    func request(for conversation: AIConversation) throws -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appending(path: "messages"))
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        addHeaders(to: &request)
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try body(for: conversation).encoded()
        return request
    }

    func body(for conversation: AIConversation) -> JSONValue {
        [
            "model": .string(model),
            "max_tokens": .int(Self.maxTokens),
            "system": [["type": "text", "text": .string(conversation.system), "cache_control": ["type": "ephemeral"]]],
            "messages": .array(Self.messages(for: conversation.turns)),
            "tools": .array(Self.tools(handOff: conversation.request?.allowsHandOff == true, schema: conversation.schema ?? schema)),
            "tool_choice": ["type": "auto"],
            "stream": true,
        ]
    }

    static func tools(handOff: Bool, schema: JSONValue) -> [JSONValue] {
        var tools: [JSONValue] = [
            [
                "name": .string(Self.toolName),
                "description": "Saves the complete Orbit app manifest. Call it exactly once with the whole manifest as input.",
                "input_schema": inputSchema(from: schema),
            ],
            [
                "name": .string(Self.missingDataToolName),
                "description": "Reports that the request needs data no Orbit data key provides. Call it instead of save_miniapp.",
                "input_schema": [
                    "type": "object",
                    "properties": [
                        "data": ["type": "string", "description": "What is missing, in German."],
                        "reason": ["type": "string", "description": "One German sentence why the app needs it."],
                        "suggestedKey": ["type": "string", "description": "A data key name that would provide it."],
                    ],
                    "required": ["data", "reason"],
                ],
            ],
        ]
        if handOff {
            tools.append([
                "name": .string(handOffToolName),
                "description": "Hands a request that is too big for one manifest to a coding agent. Call it instead of save_miniapp.",
                "input_schema": [
                    "type": "object",
                    "properties": ["reason": ["type": "string", "description": "One short English sentence why."]],
                    "required": ["reason"],
                ],
            ])
        }
        return tools
    }

    func addHeaders(to request: inout URLRequest) {
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
    }

    /// The schema's own `$schema` and `$id` are document metadata, not part of a tool's input schema.
    static func inputSchema(from schema: JSONValue) -> JSONValue {
        guard case .object(var object) = schema else { return schema }
        object["$schema"] = nil
        object["$id"] = nil
        return .object(object)
    }

    static func messages(for turns: [AITurn]) -> [JSONValue] {
        var messages: [JSONValue] = []
        var pendingToolUse: String?
        for turn in turns {
            switch turn {
            case .user(let text):
                messages.append(["role": "user", "content": .string(text)])
                pendingToolUse = nil
            case .assistant(let reply):
                let content = reply.content ?? [["type": "text", "text": .string(reply.text)]]
                messages.append(["role": "assistant", "content": content])
                pendingToolUse = reply.toolUseID
            case .repair(let text):
                if let id = pendingToolUse {
                    messages.append(["role": "user", "content": [[
                        "type": "tool_result", "tool_use_id": .string(id), "is_error": true, "content": .string(text),
                    ]]])
                } else {
                    messages.append(["role": "user", "content": .string(text)])
                }
                pendingToolUse = nil
            }
        }
        return messages
    }

    static func reply(from data: Data) throws -> AIReply {
        guard let response = try? JSONValue.decode(data) else { throw AIError.unreadableResponse(.anthropic) }
        return try reply(from: response)
    }

    static func reply(from response: JSONValue) throws -> AIReply {
        guard let content = response["content"]?.array else { throw AIError.unreadableResponse(.anthropic) }
        switch response["stop_reason"]?.string {
        case "refusal": throw AIError.refused
        case "max_tokens": throw AIError.truncated
        default: break
        }
        if let call = content.first(where: { $0["type"]?.string == "tool_use" && $0["name"]?.string == toolName }),
           let input = call["input"], let json = try? input.encoded(pretty: true) {
            return AIReply(text: String(decoding: json, as: UTF8.self), content: .array(content), toolUseID: call["id"]?.string)
        }
        if let call = content.first(where: { $0["type"]?.string == "tool_use" && $0["name"]?.string == missingDataToolName }),
           let input = call["input"], let json = try? JSONValue.object(["missingData": input]).encoded() {
            return AIReply(text: String(decoding: json, as: UTF8.self), content: .array(content), toolUseID: call["id"]?.string)
        }
        if let call = content.first(where: { $0["type"]?.string == "tool_use" && $0["name"]?.string == handOffToolName }),
           let input = call["input"], let json = try? JSONValue.object(["handOff": input]).encoded() {
            return AIReply(text: String(decoding: json, as: UTF8.self), content: .array(content), toolUseID: call["id"]?.string)
        }
        let text = content.filter { $0["type"]?.string == "text" }.compactMap { $0["text"]?.string }.joined(separator: "\n")
        return AIReply(text: text, content: .array(content))
    }

    /// Rebuilds the message (`content`, `stop_reason`) from its stream events, so a repair round can
    /// send the content blocks back unchanged.
    static func message(fromStream data: Data) throws -> JSONValue {
        var blocks: [Int: [String: JSONValue]] = [:]
        var toolInput: [Int: String] = [:]
        var stopReason = JSONValue.null
        for event in ServerSentEvents.parse(String(decoding: data, as: UTF8.self)) {
            guard let payload = try? JSONValue.decode(Data(event.data.utf8)) else { continue }
            let index = payload["index"]?.int ?? 0
            switch payload["type"]?.string {
            case "content_block_start":
                blocks[index] = payload["content_block"]?.object ?? [:]
            case "content_block_delta":
                guard let delta = payload["delta"] else { continue }
                func append(_ field: String, _ key: String) {
                    let text = (blocks[index]?[field]?.string ?? "") + (delta[key]?.string ?? "")
                    blocks[index, default: [:]][field] = .string(text)
                }
                switch delta["type"]?.string {
                case "text_delta": append("text", "text")
                case "thinking_delta": append("thinking", "thinking")
                case "signature_delta": blocks[index, default: [:]]["signature"] = delta["signature"]
                case "input_json_delta": toolInput[index, default: ""] += delta["partial_json"]?.string ?? ""
                default: break
                }
            case "message_delta":
                stopReason = payload["delta"]?["stop_reason"] ?? stopReason
            case "error":
                throw streamError(payload["error"])
            default:
                break
            }
        }
        if stopReason == .null, blocks.isEmpty { throw AIError.unreadableResponse(.anthropic) }
        for (index, json) in toolInput where !json.isEmpty {
            guard let input = try? JSONValue.decode(Data(json.utf8)) else {
                if stopReason == "max_tokens" { throw AIError.truncated }
                throw AIError.unreadableResponse(.anthropic)
            }
            blocks[index]?["input"] = input
        }
        let content = blocks.keys.sorted().map { JSONValue.object(blocks[$0]!) }
        return ["content": .array(content), "stop_reason": stopReason]
    }

    private static func streamError(_ error: JSONValue?) -> AIError {
        switch error?["type"]?.string {
        case "overloaded_error": .overloaded(.anthropic)
        case "rate_limit_error": .rateLimited(.anthropic)
        default: .badRequest(.anthropic, error?["message"]?.string ?? "Error in the response stream")
        }
    }
}
