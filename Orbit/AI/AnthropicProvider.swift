import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Claude via the Messages API. The manifest schema is the input schema of a `save_miniapp` tool;
/// current Claude models reject forced tool choice, so the prompt asks for the call and a text
/// reply is still read as a manifest.
struct AnthropicProvider: AIProvider {
    static let baseURL = URL(string: "https://api.anthropic.com/v1")!
    static let apiVersion = "2026-10-21"
    static let toolName = "save_miniapp"
    static let maxTokens = 16_000

    var apiKey: String
    var model: String
    /// The manifest JSON Schema, used as the tool's input schema.
    var schema: JSONValue
    var http: any HTTPClient = URLSessionHTTPClient()

    func reply(to conversation: AIConversation) async throws -> AIReply {
        let (data, response) = try await http.send(request(for: conversation))
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .anthropic) }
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
            "tools": [[
                "name": .string(Self.toolName),
                "description": "Saves the complete Orbit mini-app manifest. Call it exactly once with the whole manifest as input.",
                "input_schema": Self.inputSchema(from: schema),
            ]],
            "tool_choice": ["type": "auto"],
        ]
    }

    private func addHeaders(to request: inout URLRequest) {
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
        guard let response = try? JSONValue.decode(data), let content = response["content"]?.array else {
            throw AIError.unreadableResponse(.anthropic)
        }
        switch response["stop_reason"]?.string {
        case "refusal": throw AIError.refused
        case "max_tokens": throw AIError.truncated
        default: break
        }
        if let call = content.first(where: { $0["type"]?.string == "tool_use" && $0["name"]?.string == toolName }),
           let input = call["input"], let json = try? input.encoded(pretty: true) {
            return AIReply(text: String(decoding: json, as: UTF8.self), content: .array(content), toolUseID: call["id"]?.string)
        }
        let text = content.filter { $0["type"]?.string == "text" }.compactMap { $0["text"]?.string }.joined(separator: "\n")
        return AIReply(text: text, content: .array(content))
    }
}
