import Foundation
#if canImport(Security)
import Security
#endif

/// Where API keys live. The app uses the Keychain; tests use a fake.
protocol APIKeyStore: Sendable {
    func key(for provider: AIProviderKind) throws -> String?
    func setKey(_ key: String, for provider: AIProviderKind) throws
    func deleteKey(for provider: AIProviderKind) throws
}

extension APIKeyStore {
    /// "hinterlegt · …abcd", or nil without a key.
    func maskedKey(for provider: AIProviderKind) -> String? {
        guard let key = try? key(for: provider), !key.isEmpty else { return nil }
        return APIKeyMask.text(for: key)
    }
}

enum APIKeyMask {
    static func text(for key: String) -> String {
        key.count >= 8 ? "hinterlegt · …\(key.suffix(4))" : "hinterlegt"
    }

    /// Pasted keys often carry a trailing newline or spaces.
    static func normalized(_ key: String) -> String {
        key.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct KeychainError: Error, LocalizedError, Equatable {
    var status: Int32

    var errorDescription: String? { "Der Schlüsselbund hat den Zugriff verweigert (Fehler \(status))." }
}

#if canImport(Security)
/// Generic passwords in the app's own Keychain: readable after the first unlock, never synced,
/// not shared with the App Group or the extensions.
struct Keychain: Sendable {
    var service: String

    func data(account: String) throws -> Data? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return data
    }

    func set(_ data: Data, account: String) throws {
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(baseQuery(account) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery(account)
            add.merge(update) { _, new in new }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
    }
}

struct KeychainAPIKeyStore: APIKeyStore {
    var keychain = Keychain(service: "dev.rudek.orbit.ai-provider")

    func key(for provider: AIProviderKind) throws -> String? {
        try keychain.data(account: provider.rawValue).map { String(decoding: $0, as: UTF8.self) }
    }

    func setKey(_ key: String, for provider: AIProviderKind) throws {
        try keychain.set(Data(key.utf8), account: provider.rawValue)
    }

    func deleteKey(for provider: AIProviderKind) throws {
        try keychain.delete(account: provider.rawValue)
    }
}
#endif

/// The chosen provider and models. Not secret, so plain app defaults (not the App Group).
struct AISettings {
    var defaults: UserDefaults = .standard

    var provider: AIProviderKind {
        get { defaults.string(forKey: "AIProvider").flatMap(AIProviderKind.init(rawValue:)) ?? .anthropic }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "AIProvider") }
    }

    func model(for provider: AIProviderKind) -> String {
        let stored = defaults.string(forKey: "AIModel.\(provider.rawValue)")?.trimmingCharacters(in: .whitespaces) ?? ""
        return stored.isEmpty ? provider.defaultModel : stored
    }

    func setModel(_ model: String, for provider: AIProviderKind) {
        let trimmed = model.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == provider.defaultModel {
            defaults.removeObject(forKey: "AIModel.\(provider.rawValue)")
        } else {
            defaults.set(trimmed, forKey: "AIModel.\(provider.rawValue)")
        }
    }

    /// The model for prompts typed on the home screen; `fallback` (the provider's fast default) when none is stored.
    func fastModel(for provider: AIProviderKind, fallback: String) -> String {
        let stored = defaults.string(forKey: "AIFastModel.\(provider.rawValue)")?.trimmingCharacters(in: .whitespaces) ?? ""
        return stored.isEmpty ? fallback : stored
    }

    func setFastModel(_ model: String, for provider: AIProviderKind, fallback: String) {
        let trimmed = model.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == fallback {
            defaults.removeObject(forKey: "AIFastModel.\(provider.rawValue)")
        } else {
            defaults.set(trimmed, forKey: "AIFastModel.\(provider.rawValue)")
        }
    }
}

/// Builds the provider for the current settings and key.
struct AIProviderFactory: Sendable {
    var keys: any APIKeyStore
    var schema: JSONValue
    var http: any HTTPClient = URLSessionHTTPClient()
    var onDevice: any OnDeviceLanguageModel = AIProviderFactory.systemModel
    var compactPrompt = CompactPrompt(bindings: CompactBinding.catalog, fallbackKeys: CompactBinding.fallbackKeys)

    static var systemModel: any OnDeviceLanguageModel {
        #if canImport(FoundationModels)
        FoundationLanguageModel()
        #else
        UnavailableOnDeviceModel()
        #endif
    }

    func hasKey(_ kind: AIProviderKind) -> Bool {
        kind != .appleIntelligence && keys.maskedKey(for: kind) != nil
    }

    /// The provider that generates for `preferred`: itself, or Apple Intelligence without a key.
    func resolve(_ preferred: AIProviderKind) -> Result<AIProviderKind, AIError> {
        AIProviderSelection.resolve(preferred: preferred, hasKey: hasKey, onDevice: onDevice.availability)
    }

    func provider(_ kind: AIProviderKind, model: String) throws -> any AIProvider {
        switch kind {
        case .anthropic: AnthropicProvider(apiKey: try key(kind), model: model, schema: schema, http: http)
        case .deepseek: DeepSeekProvider(apiKey: try key(kind), model: model, http: http)
        case .chatgpt: ChatGPTProvider(session: ChatGPTSession(keys: keys, http: http), model: model, http: http)
        case .appleIntelligence: OnDeviceProvider(model: onDevice, prompt: compactPrompt)
        }
    }

    /// The model list for a provider with a stored key.
    func modelListing(_ kind: AIProviderKind) throws -> any AIModelListing {
        guard let listing = try provider(kind, model: kind.defaultModel) as? any AIModelListing else { throw AIError.missingKey(kind) }
        return listing
    }

    private func key(_ kind: AIProviderKind) throws -> String {
        guard let key = try keys.key(for: kind), !key.isEmpty else { throw AIError.missingKey(kind) }
        return key
    }
}
