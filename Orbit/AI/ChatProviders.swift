import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A tool the chat model may call.
struct ChatTool: Equatable, Sendable {
    var name: String
    var description: String
    /// JSON Schema of the input object.
    var parameters: JSONValue
}

struct ChatToolCall: Equatable, Sendable {
    var id: String
    var name: String
    var arguments: JSONValue
}

struct ChatToolOutput: Equatable, Sendable {
    var callID: String
    var name: String
    var content: String
}

/// One model turn: its text and the tools it called.
struct ChatModelReply: Equatable, Sendable {
    var text: String
    var calls: [ChatToolCall] = []
    /// Anthropic: the content blocks, sent back unchanged (thinking blocks need their signatures).
    var content: JSONValue?
}

/// A chat transcript independent of the provider's wire format.
enum ChatItem: Equatable, Sendable {
    case user(String)
    case assistant(ChatModelReply)
    case toolOutputs([ChatToolOutput])
}

struct ChatModelRequest: Sendable {
    /// The fixed instructions (cached where the provider allows).
    var system: String
    /// Per-request context after the instructions: the date and the person's mini-apps.
    var context: String = ""
    var items: [ChatItem]
    var tools: [ChatTool] = []
    /// false: the model must answer in text (tools stay declared because the transcript may use them).
    var allowTools = true
}

/// A provider that answers in a conversation and can call tools.
protocol ChatModel: Sendable {
    func respond(_ request: ChatModelRequest) async throws -> ChatModelReply
}

// MARK: Anthropic

extension AnthropicProvider: ChatModel {
    static let chatMaxTokens = 4_096

    func respond(_ request: ChatModelRequest) async throws -> ChatModelReply {
        var urlRequest = URLRequest(url: Self.baseURL.appending(path: "messages"))
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 120
        addHeaders(to: &urlRequest)
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.httpBody = try chatBody(for: request).encoded()
        let (data, response) = try await http.send(urlRequest)
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .anthropic) }
        let message = ServerSentEvents.isEventStream(response) ? try Self.message(fromStream: data)
            : try JSONValue.decode(data)
        return try Self.chatReply(from: message)
    }

    func chatBody(for request: ChatModelRequest) -> JSONValue {
        var system: [JSONValue] = [["type": "text", "text": .string(request.system), "cache_control": ["type": "ephemeral"]]]
        if !request.context.isEmpty {
            system.append(["type": "text", "text": .string(request.context)])
        }
        var body: [String: JSONValue] = [
            "model": .string(model),
            "max_tokens": .int(Self.chatMaxTokens),
            "system": .array(system),
            "messages": .array(Self.chatMessages(for: request.items)),
            "stream": true,
        ]
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map {
                ["name": .string($0.name), "description": .string($0.description), "input_schema": $0.parameters]
            })
            body["tool_choice"] = request.allowTools ? ["type": "auto"] : ["type": "none"]
        }
        return .object(body)
    }

    static func chatMessages(for items: [ChatItem]) -> [JSONValue] {
        items.map { item in
            switch item {
            case .user(let text):
                return ["role": "user", "content": .string(text)]
            case .assistant(let reply):
                if let content = reply.content { return ["role": "assistant", "content": content] }
                var blocks: [JSONValue] = reply.text.isEmpty ? [] : [["type": "text", "text": .string(reply.text)]]
                blocks += reply.calls.map { ["type": "tool_use", "id": .string($0.id), "name": .string($0.name), "input": $0.arguments] }
                return ["role": "assistant", "content": .array(blocks)]
            case .toolOutputs(let outputs):
                return ["role": "user", "content": .array(outputs.map {
                    ["type": "tool_result", "tool_use_id": .string($0.callID), "content": .string($0.content)]
                })]
            }
        }
    }

    static func chatReply(from message: JSONValue) throws -> ChatModelReply {
        guard let content = message["content"]?.array else { throw AIError.unreadableResponse(.anthropic) }
        let text = content.filter { $0["type"]?.string == "text" }.compactMap { $0["text"]?.string }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let calls = content.filter { $0["type"]?.string == "tool_use" }.compactMap { block -> ChatToolCall? in
            guard let id = block["id"]?.string, let name = block["name"]?.string else { return nil }
            return ChatToolCall(id: id, name: name, arguments: block["input"] ?? [:])
        }
        switch message["stop_reason"]?.string {
        case "refusal": throw AIError.refused
        case "max_tokens" where text.isEmpty && calls.isEmpty: throw AIError.truncated
        default: break
        }
        return ChatModelReply(text: text, calls: calls, content: .array(content))
    }
}

// MARK: DeepSeek

/// DeepSeek speaks OpenAI's function calling: `tools`, `tool_calls` with JSON-string arguments, `tool` messages.
extension DeepSeekProvider: ChatModel {
    static let chatMaxTokens = 4_096

    func respond(_ request: ChatModelRequest) async throws -> ChatModelReply {
        var urlRequest = URLRequest(url: Self.baseURL.appending(path: "chat/completions"))
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 120
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try chatBody(for: request).encoded()
        let (data, response) = try await http.send(urlRequest)
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .deepseek) }
        return try Self.chatReply(from: data)
    }

    func chatBody(for request: ChatModelRequest) -> JSONValue {
        let system = request.context.isEmpty ? request.system : request.system + "\n\n" + request.context
        var messages: [JSONValue] = [["role": "system", "content": .string(system)]]
        for item in request.items {
            switch item {
            case .user(let text):
                messages.append(["role": "user", "content": .string(text)])
            case .assistant(let reply):
                var message: [String: JSONValue] = ["role": "assistant", "content": .string(reply.text)]
                if !reply.calls.isEmpty {
                    message["tool_calls"] = .array(reply.calls.map { call in
                        let arguments = (try? call.arguments.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                        return ["id": .string(call.id), "type": "function",
                                "function": ["name": .string(call.name), "arguments": .string(arguments)]]
                    })
                }
                messages.append(.object(message))
            case .toolOutputs(let outputs):
                messages += outputs.map { ["role": "tool", "tool_call_id": .string($0.callID), "content": .string($0.content)] }
            }
        }
        var body: [String: JSONValue] = [
            "model": .string(model),
            "messages": .array(messages),
            "max_tokens": .int(Self.chatMaxTokens),
            "stream": false,
        ]
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map {
                ["type": "function", "function": ["name": .string($0.name), "description": .string($0.description), "parameters": $0.parameters]]
            })
            body["tool_choice"] = request.allowTools ? "auto" : "none"
        }
        return .object(body)
    }

    static func chatReply(from data: Data) throws -> ChatModelReply {
        guard let response = try? JSONValue.decode(data), let choice = response["choices"]?.array?.first,
              let message = choice["message"] else {
            throw AIError.unreadableResponse(.deepseek)
        }
        let text = (message["content"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let calls = (message["tool_calls"]?.array ?? []).compactMap { call -> ChatToolCall? in
            guard let id = call["id"]?.string, let name = call["function"]?["name"]?.string else { return nil }
            let arguments = call["function"]?["arguments"]?.string.flatMap { try? JSONValue.decode(Data($0.utf8)) } ?? [:]
            return ChatToolCall(id: id, name: name, arguments: arguments)
        }
        switch choice["finish_reason"]?.string {
        case "content_filter": throw AIError.refused
        case "length" where text.isEmpty && calls.isEmpty: throw AIError.truncated
        default: break
        }
        return ChatModelReply(text: text, calls: calls)
    }
}
