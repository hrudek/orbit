import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// DeepSeek's OpenAI-compatible chat completions in JSON mode (`response_format: json_object`).
struct DeepSeekProvider: AIProvider {
    static let baseURL = URL(string: "https://api.deepseek.com")!
    static let maxTokens = 16_000

    var apiKey: String
    var model: String
    var http: any HTTPClient = URLSessionHTTPClient()

    func reply(to conversation: AIConversation) async throws -> AIReply {
        let (data, response) = try await http.send(request(for: conversation))
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .deepseek) }
        return try Self.reply(from: data)
    }

    func testConnection() async throws {
        var request = URLRequest(url: Self.baseURL.appending(path: "models"))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await http.send(request)
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .deepseek) }
    }

    func request(for conversation: AIConversation) throws -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appending(path: "chat/completions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try body(for: conversation).encoded()
        return request
    }

    func body(for conversation: AIConversation) -> JSONValue {
        var messages: [JSONValue] = [["role": "system", "content": .string(conversation.system)]]
        for turn in conversation.turns {
            switch turn {
            case .user(let text), .repair(let text):
                messages.append(["role": "user", "content": .string(text)])
            case .assistant(let reply):
                messages.append(["role": "assistant", "content": .string(reply.text)])
            }
        }
        return [
            "model": .string(model),
            "messages": .array(messages),
            "response_format": ["type": "json_object"],
            "max_tokens": .int(Self.maxTokens),
            "stream": false,
        ]
    }

    /// JSON mode can return blank content; that reads as an unusable manifest and gets a repair round.
    static func reply(from data: Data) throws -> AIReply {
        guard let response = try? JSONValue.decode(data), let choice = response["choices"]?.array?.first else {
            throw AIError.unreadableResponse(.deepseek)
        }
        switch choice["finish_reason"]?.string {
        case "length": throw AIError.truncated
        case "content_filter": throw AIError.refused
        default: break
        }
        return AIReply(text: choice["message"]?["content"]?.string ?? "")
    }
}
