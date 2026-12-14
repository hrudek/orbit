import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum AIProviderKind: String, CaseIterable, Identifiable, Sendable {
    case anthropic
    case deepseek
    /// The person's ChatGPT subscription, signed in like Codex CLI: no API key, tokens in the Keychain.
    case chatgpt
    /// Apple's on-device model (Foundation Models): no key, no model choice.
    case appleIntelligence

    var id: Self { self }

    /// The providers that need an API key and offer a model list.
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

    /// The model that reads prompts typed on the home screen: the provider's fast tier. ChatGPT names its small
    /// models differently per release, so its pick comes from the live list (`fastModel(in:)`).
    var defaultFastModel: String {
        switch self {
        case .anthropic: "claude-haiku-5-5"
        case .deepseek, .chatgpt, .appleIntelligence: defaultModel
        }
    }

    /// The fast default for this list: ChatGPT's nano, else mini, else fast model; the fixed default otherwise.
    func fastModel(in models: [AIModelInfo]) -> String {
        guard self == .chatgpt else { return defaultFastModel }
        for tier in ["nano", "mini", "fast", "flash"] {
            if let model = models.first(where: { $0.id.localizedCaseInsensitiveContains(tier) }) { return model.id }
        }
        return defaultFastModel
    }
}

/// One turn of a generation conversation, independent of the provider's wire format.
enum AITurn: Hashable, Sendable {
    case user(String)
    case assistant(AIReply)
    /// What was wrong with the previous reply; answers its tool call when there was one.
    case repair(String)
}

struct AIReply: Hashable, Sendable {
    /// The manifest candidate: the tool input as JSON, or the reply text.
    var text: String
    /// Anthropic: the reply's content blocks, sent back unchanged in a repair round.
    var content: JSONValue?
    /// Anthropic: the id of the `save_miniapp` call, answered by the next repair turn.
    var toolUseID: String?
}

struct AIConversation: Sendable {
    var system: String
    var turns: [AITurn]
    /// What the conversation generates; Apple Intelligence builds its own short prompt from it.
    var request: MiniAppRequest?
    /// The manifest schema for this request (Anthropic's tool input schema); nil uses the provider's own.
    var schema: JSONValue?
}

protocol AIProvider: Sendable {
    func reply(to conversation: AIConversation) async throws -> AIReply
    /// A cheap authenticated request that fails like a generation would with a bad key.
    func testConnection() async throws
}

protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionHTTPClient: HTTPClient {
    var session: URLSession = .shared
    /// true: URL errors reach the caller unchanged, so it can tell a dropped connection from a real failure.
    var passesURLErrors = false

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AIError.network("Keine HTTP-Antwort") }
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
    /// The ChatGPT plan's usage limit; `resetsAt` when ChatGPT says.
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
            "Du bist nicht mit ChatGPT angemeldet. Melde dich unter „KI-Anbieter“ mit ChatGPT an."
        case .unauthorized(.chatgpt):
            "Deine ChatGPT-Anmeldung ist abgelaufen. Melde dich unter „KI-Anbieter“ erneut mit ChatGPT an."
        case .forbidden(.chatgpt):
            "ChatGPT erlaubt diesem Konto die Anfrage nicht (403). Prüfe dein Abo und das Modell unter „KI-Anbieter“."
        case .usageLimit(let resetsAt):
            if let resetsAt {
                "Du hast das Nutzungslimit deines ChatGPT-Abos erreicht. Wieder verfügbar \(resetsAt.formatted(.relative(presentation: .named)))."
            } else {
                "Du hast das Nutzungslimit deines ChatGPT-Abos erreicht. Versuche es später erneut."
            }
        case .missingKey(let provider):
            "Für \(provider.title) ist kein API-Schlüssel hinterlegt. Trage ihn unter „KI-Anbieter“ ein."
        case .unauthorized(let provider):
            "\(provider.title) hat den API-Schlüssel abgelehnt (401). Prüfe oder ersetze ihn unter „KI-Anbieter“."
        case .forbidden(let provider):
            "\(provider.title) erlaubt diesem API-Schlüssel die Anfrage nicht (403). Prüfe die Berechtigungen des Schlüssels und das Modell unter „KI-Anbieter“."
        case .insufficientBalance(let provider):
            "Das Guthaben bei \(provider.title) reicht nicht aus."
        case .rateLimited(let provider):
            "\(provider.title) meldet zu viele Anfragen. Versuche es in einer Minute erneut."
        case .overloaded(let provider):
            "\(provider.title) ist gerade überlastet. Versuche es gleich noch einmal."
        case .badRequest(let provider, let message):
            "\(provider.title) hat die Anfrage abgelehnt: \(message)"
        case .server(let provider, let status):
            "\(provider.title) hat einen Serverfehler gemeldet (\(status))."
        case .network(let message):
            "Keine Verbindung zum KI-Anbieter: \(message)"
        case .refused:
            "Das Modell hat die Anfrage abgelehnt. Formuliere sie anders."
        case .truncated:
            "Die Antwort des Modells wurde abgeschnitten. Beschreibe eine kleinere App."
        case .unreadableResponse(let provider):
            "Die Antwort von \(provider.title) war nicht lesbar."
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

    /// Maps an unsuccessful HTTP status; `body` supplies the provider's message for 400 and 422.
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

    /// Both providers answer `{"error": {"message": …}}`.
    private static func errorMessage(in body: Data) -> String? {
        (try? JSONValue.decode(body))?["error"]?["message"]?.string
    }
}
