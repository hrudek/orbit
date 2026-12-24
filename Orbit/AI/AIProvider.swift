import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum AIProviderKind: String, CaseIterable, Identifiable, Sendable {
    case anthropic
    case deepseek
    case chatgpt
    case appleIntelligence

    var id: Self { self }

    static let remote: [AIProviderKind] = [.anthropic, .deepseek]

    var title: String {
        switch self {
        case .anthropic: "Anthropic"
        case .deepseek: "DeepSeek"
        case .chatgpt: "ChatGPT (Abo)"
        case .appleIntelligence: "Apple Intelligence"
        }
    }

    var defaultModel: String {
        switch self {
        case .anthropic: "claude-sonnet-5-5"
        case .deepseek: "deepseek-flash"
        case .chatgpt: "gpt-6.1-terra"
        case .appleIntelligence: ""
        }
    }

    var defaultFastModel: String {
        switch self {
        case .anthropic: "claude-haiku-5-5"
        case .deepseek, .chatgpt, .appleIntelligence: defaultModel
        }
    }

    func fastModel(in models: [AIModelInfo]) -> String {
        guard self == .chatgpt else { return defaultFastModel }
        for tier in ["nano", "mini", "fast", "flash"] {
            if let model = models.first(where: { $0.id.localizedCaseInsensitiveContains(tier) }) { return model.id }
        }
        return defaultFastModel
    }
}

enum AITurn: Hashable, Sendable {
    case user(String)
    case assistant(AIReply)
    case repair(String)
}

struct AIReply: Hashable, Sendable {
    var text: String
    var content: JSONValue?
    var toolUseID: String?
}

struct AIConversation: Sendable {
    var system: String
    var turns: [AITurn]
    var request: MiniAppRequest?
    var schema: JSONValue?
}

protocol AIProvider: Sendable {
    func reply(to conversation: AIConversation) async throws -> AIReply
    func testConnection() async throws
}

protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionHTTPClient: HTTPClient {
    var session: URLSession = .shared
    var passesURLErrors = false

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AIError.network("No HTTP response") }
            return (data, http)
        } catch let error as URLError where passesURLErrors {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw AIError.network(error.localizedDescription)
        }
    }
}

enum AIError: Error, Equatable, LocalizedError {
    case missingKey(AIProviderKind)
    case unauthorized(AIProviderKind)
    case forbidden(AIProviderKind)
    case insufficientBalance(AIProviderKind)
    case rateLimited(AIProviderKind)
    case usageLimit(resetsAt: Date?)
    case overloaded(AIProviderKind)
    case badRequest(AIProviderKind, String)
    case server(AIProviderKind, Int)
    case network(String)
    case refused
    case truncated
    case unreadableResponse(AIProviderKind)
    case invalidOutput([String])
    case onDeviceUnavailable(OnDeviceAvailability)
    case contextTooLong
    case guardrail
    case unsupportedLanguage
    case tooLargeToEditOnDevice
    case tooComplexOnDevice
    case webAppOnDevice

    var errorDescription: String? {
        switch self {
        case .missingKey(.chatgpt):
            "Not signed in to ChatGPT. Sign in under Settings › AI providers."
        case .unauthorized(.chatgpt):
            "Your ChatGPT sign-in expired. Sign in again under Settings › AI providers."
        case .forbidden(.chatgpt):
            "ChatGPT doesn't allow this request for your account (403). Check your plan and model under Settings › AI providers."
        case .usageLimit(let resetsAt):
            if let resetsAt {
                "You've reached your ChatGPT usage limit. Available again \(resetsAt.formatted(.relative(presentation: .named)))."
            } else {
                "You've reached your ChatGPT usage limit. Try again later."
            }
        case .missingKey(let provider):
            "No API key for \(provider.title) — add one in Settings › AI providers."
        case .unauthorized(let provider):
            "\(provider.title) rejected the API key (401). Check or replace it in Settings › AI providers."
        case .forbidden(let provider):
            "\(provider.title) doesn't allow this request for the API key (403). Check the key's permissions and the model in Settings › AI providers."
        case .insufficientBalance(let provider):
            "Not enough credit at \(provider.title)."
        case .rateLimited(let provider):
            "\(provider.title) reports too many requests. Try again in a minute."
        case .overloaded(let provider):
            "\(provider.title) is overloaded right now. Try again shortly."
        case .badRequest(let provider, let message):
            "\(provider.title) rejected the request: \(message)"
        case .server(let provider, let status):
            "\(provider.title) reported a server error (\(status))."
        case .network(let message):
            "Couldn't reach the AI provider: \(message)"
        case .refused:
            "The model declined the request. Try phrasing it differently."
        case .truncated:
            "The model's response was cut off. Describe a smaller app."
        case .unreadableResponse(let provider):
            "\(provider.title)'s response was unreadable."
        case .invalidOutput(let issues):
            "The model did not return a valid manifest, even after corrections:\n"
                + issues.prefix(8).map { "• \($0)" }.joined(separator: "\n")
        case .onDeviceUnavailable(let availability):
            availability.reason ?? "Apple Intelligence is not available right now."
        case .contextTooLong:
            "The description is too long for Apple Intelligence. Describe a simpler app or add an API key."
        case .guardrail:
            "Apple Intelligence declined the request for safety reasons. Try phrasing it differently."
        case .tooLargeToEditOnDevice:
            "This app is too large to edit on-device. Add an API key to change it."
        case .tooComplexOnDevice:
            "This change is too complex on-device. Add an API key to make it."
        case .webAppOnDevice:
            "Apple Intelligence can't edit web apps. Add an API key or sign in with ChatGPT to change it."
        case .unsupportedLanguage:
            "Apple Intelligence does not support the language of this request or device."
        }
    }

    static func from(status: Int, body: Data, provider: AIProviderKind) -> AIError {
        switch status {
        case 401: .unauthorized(provider)
        case 403: .forbidden(provider)
        case 402: .insufficientBalance(provider)
        case 429: .rateLimited(provider)
        case 503, 529: .overloaded(provider)
        case 400..<500: .badRequest(provider, errorMessage(in: body) ?? "HTTP \(status)")
        default: .server(provider, status)
        }
    }

    private static func errorMessage(in body: Data) -> String? {
        (try? JSONValue.decode(body))?["error"]?["message"]?.string
    }
}
