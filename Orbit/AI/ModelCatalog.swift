import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct AIModelInfo: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var displayName: String
    var createdAt: Date?
}

protocol AIModelListing: Sendable {
    func models() async throws -> [AIModelInfo]
}

extension AnthropicProvider: AIModelListing {
    func models() async throws -> [AIModelInfo] {
        var models: [AIModelInfo] = []
        var after: String?
        repeat {
            var query = [URLQueryItem(name: "limit", value: "1000")]
            if let after { query.append(URLQueryItem(name: "after_id", value: after)) }
            var request = URLRequest(url: Self.baseURL.appending(path: "models").appending(queryItems: query))
            addHeaders(to: &request)
            let (data, response) = try await http.send(request)
            guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .anthropic) }
            let page = try Self.modelPage(from: data)
            models += page.models
            after = page.hasMore ? page.lastID : nil
        } while after != nil
        return AIModelInfo.newestFirst(models)
    }

    static func modelPage(from data: Data) throws -> (models: [AIModelInfo], hasMore: Bool, lastID: String?) {
        guard let response = try? JSONValue.decode(data), let entries = response["data"]?.array else {
            throw AIError.unreadableResponse(.anthropic)
        }
        let models = entries.compactMap { entry -> AIModelInfo? in
            guard let id = entry["id"]?.string, !id.isEmpty else { return nil }
            let name = entry["display_name"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? id
            return AIModelInfo(id: id, displayName: name, createdAt: entry["created_at"]?.string.flatMap(AIModelInfo.date(from:)))
        }
        let lastID = response["last_id"]?.string ?? models.last?.id
        return (models, response["has_more"] == .bool(true) && lastID != nil, lastID)
    }
}

extension DeepSeekProvider: AIModelListing {
    func models() async throws -> [AIModelInfo] {
        var request = URLRequest(url: Self.baseURL.appending(path: "models"))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await http.send(request)
        guard response.statusCode == 200 else { throw AIError.from(status: response.statusCode, body: data, provider: .deepseek) }
        return try Self.models(from: data)
    }

    static func models(from data: Data) throws -> [AIModelInfo] {
        guard let response = try? JSONValue.decode(data), let entries = response["data"]?.array else {
            throw AIError.unreadableResponse(.deepseek)
        }
        let models = entries.compactMap { entry -> AIModelInfo? in
            guard let id = entry["id"]?.string, !id.isEmpty, !id.localizedCaseInsensitiveContains("embed") else { return nil }
            return AIModelInfo(id: id, displayName: id, createdAt: entry["created"]?.int.map { Date(timeIntervalSince1970: TimeInterval($0)) })
        }
        return AIModelInfo.newestFirst(models)
    }
}

extension AIModelInfo {
    static func newestFirst(_ models: [AIModelInfo]) -> [AIModelInfo] {
        var seen = Set<String>()
        let unique = models.filter { seen.insert($0.id).inserted }
        return unique.enumerated().sorted { a, b in
            switch (a.element.createdAt, b.element.createdAt) {
            case let (x?, y?) where x != y: x > y
            case (_?, nil): true
            case (nil, _?): false
            default: a.offset < b.offset
            }
        }.map(\.element)
    }

    static func date(from text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }
}

struct AIModelCache {
    struct Entry: Codable, Equatable {
        var models: [AIModelInfo]
        var fetched: Date
    }

    var defaults: UserDefaults = .standard

    func entry(for provider: AIProviderKind) -> Entry? {
        defaults.data(forKey: key(provider)).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }

    func store(_ models: [AIModelInfo], for provider: AIProviderKind, at date: Date = .now) {
        guard let data = try? JSONEncoder().encode(Entry(models: models, fetched: date)) else { return }
        defaults.set(data, forKey: key(provider))
    }

    func clear(_ provider: AIProviderKind) {
        defaults.removeObject(forKey: key(provider))
    }

    private func key(_ provider: AIProviderKind) -> String { "AIModels.\(provider.rawValue)" }
}

struct AIModelPickerState: Equatable {
    enum Selection: Hashable {
        case model(String)
        case custom
    }

    struct Option: Hashable, Identifiable {
        var id: String
        var title: String
        var isDefault: Bool
    }

    var defaultModel: String
    var models: [AIModelInfo]
    var selected: String

    var options: [Option] {
        var options = models.map { Option(id: $0.id, title: $0.displayName, isDefault: $0.id == defaultModel) }
        if !options.contains(where: \.isDefault) {
            options.insert(Option(id: defaultModel, title: defaultModel, isDefault: true), at: 0)
        }
        return options
    }

    var selection: Selection {
        options.contains { $0.id == selected } ? .model(selected) : .custom
    }

    static func message(for error: any Error) -> String {
        switch error as? AIError {
        case .missingKey(.chatgpt)?: "Sign in with ChatGPT to load its models."
        case .unauthorized(.chatgpt)?: "The ChatGPT sign-in expired. Sign in again."
        case .usageLimit?: "The ChatGPT usage limit is reached. Try again later."
        case .missingKey(let provider)?: "No API key is stored for \(provider.title)."
        case .unauthorized(let provider)?: "\(provider.title) rejected the API key (401)."
        case .forbidden(let provider)?: "\(provider.title) does not let this key list models (403)."
        case .insufficientBalance(let provider)?: "Your \(provider.title) balance is too low."
        case .rateLimited(let provider)?: "\(provider.title) reports too many requests. Try again in a minute."
        case .overloaded(let provider)?: "\(provider.title) is overloaded. Try again shortly."
        case .badRequest(let provider, let message)?: "\(provider.title) rejected the request: \(message)"
        case .server(let provider, let status)?: "\(provider.title) reported a server error (\(status))."
        case .network(let message)?: "No connection to the provider: \(message)"
        case .unreadableResponse(let provider)?: "The model list from \(provider.title) could not be read."
        default: "The model list could not be loaded."
        }
    }

    func modelID(for selection: Selection) -> String {
        switch selection {
        case .model(let id): id
        case .custom: selected
        }
    }
}
