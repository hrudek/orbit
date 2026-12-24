import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

struct AIModelListTests {
    func anthropic(_ http: FakeHTTP) throws -> AnthropicProvider {
        AnthropicProvider(apiKey: "sk-ant", model: "m", schema: try AIFixtures.schema(), http: http)
    }

    @Test func anthropicFollowsPagesAndSortsNewestFirst() async throws {
        let http = FakeHTTP([
            (200, """
            {"data": [{"type": "model", "id": "claude-sonnet-5-5", "display_name": "Claude Sonnet 5.5", "created_at": "2026-09-01T00:00:00Z"},
                      {"type": "model", "id": "claude-haiku-4-5", "display_name": "Claude Haiku 4.5", "created_at": "2025-10-01T00:00:00Z"}],
             "has_more": true, "first_id": "claude-sonnet-5-5", "last_id": "claude-haiku-4-5"}
            """),
            (200, """
            {"data": [{"type": "model", "id": "claude-opus-5-5", "display_name": "Claude Opus 5.5", "created_at": "2026-11-20T10:00:00.123Z"}],
             "has_more": false, "first_id": "claude-opus-5-5", "last_id": "claude-opus-5-5"}
            """),
        ])
        let models = try await anthropic(http).models()
        #expect(models.map(\.id) == ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-4-5"])
        #expect(models.first?.displayName == "Claude Opus 5.5")
        #expect(http.requests.count == 2)
        let second = try #require(http.requests.last?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        #expect(second.path == "/v1/models")
        #expect(second.queryItems?.contains(URLQueryItem(name: "after_id", value: "claude-haiku-4-5")) == true)
        #expect(http.requests[0].value(forHTTPHeaderField: "x-api-key") == "sk-ant")
        #expect(http.requests[0].value(forHTTPHeaderField: "anthropic-version") == AnthropicProvider.apiVersion)
    }

    @Test func anthropicMapsErrors() async throws {
        let http = FakeHTTP([(401, #"{"type": "error", "error": {"type": "authentication_error", "message": "invalid x-api-key"}}"#)])
        await #expect(throws: AIError.unauthorized(.anthropic)) { try await anthropic(http).models() }
        await #expect(throws: AIError.unreadableResponse(.anthropic)) { try await anthropic(FakeHTTP([(200, "<html>")])).models() }
    }

    @Test func deepSeekKeepsChatModelsInTheirOrder() async throws {
        let http = FakeHTTP([(200, """
        {"object": "list", "data": [{"id": "deepseek-flash", "object": "model", "owned_by": "deepseek"},
                                    {"id": "deepseek-reasoner", "object": "model", "owned_by": "deepseek"},
                                    {"id": "deepseek-embedding", "object": "model", "owned_by": "deepseek"}]}
        """)])
        let models = try await DeepSeekProvider(apiKey: "sk", model: "m", http: http).models()
        #expect(models == [AIModelInfo(id: "deepseek-flash", displayName: "deepseek-flash"),
                           AIModelInfo(id: "deepseek-reasoner", displayName: "deepseek-reasoner")])
        #expect(http.requests.first?.url?.absoluteString == "https://api.deepseek.com/models")
        #expect(http.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer sk")
    }

    @Test func deepSeekMapsErrors() async {
        await #expect(throws: AIError.insufficientBalance(.deepseek)) {
            try await DeepSeekProvider(apiKey: "sk", model: "m", http: FakeHTTP([(402, "{}")])).models()
        }
    }

    @Test func undatedModelsFollowDatedOnesAndDuplicatesGo() {
        let old = AIModelInfo(id: "a", displayName: "A", createdAt: Date(timeIntervalSince1970: 1))
        let new = AIModelInfo(id: "b", displayName: "B", createdAt: Date(timeIntervalSince1970: 2))
        let undated = AIModelInfo(id: "c", displayName: "C")
        #expect(AIModelInfo.newestFirst([undated, old, new, old]).map(\.id) == ["b", "a", "c"])
    }

    @Test func cacheRoundTripsPerProvider() throws {
        let defaults = try #require(UserDefaults(suiteName: "AIModelListTests"))
        defaults.removePersistentDomain(forName: "AIModelListTests")
        let cache = AIModelCache(defaults: defaults)
        let models = [AIModelInfo(id: "claude-opus-5-5", displayName: "Claude Opus 5.5")]
        cache.store(models, for: .anthropic, at: Date(timeIntervalSince1970: 100))
        #expect(cache.entry(for: .anthropic) == AIModelCache.Entry(models: models, fetched: Date(timeIntervalSince1970: 100)))
        #expect(cache.entry(for: .deepseek) == nil)
        cache.clear(.anthropic)
        #expect(cache.entry(for: .anthropic) == nil)
    }
}

struct AIModelPickerStateTests {
    let models = [AIModelInfo(id: "claude-opus-5-5", displayName: "Claude Opus 5.5"),
                  AIModelInfo(id: "claude-sonnet-5-5", displayName: "Claude Sonnet 5.5")]

    @Test func marksTheDefaultInTheList() {
        let state = AIModelPickerState(defaultModel: "claude-sonnet-5-5", models: models, selected: "claude-sonnet-5-5")
        #expect(state.options.map(\.id) == ["claude-opus-5-5", "claude-sonnet-5-5"])
        #expect(state.options.filter(\.isDefault).map(\.id) == ["claude-sonnet-5-5"])
        #expect(state.selection == .model("claude-sonnet-5-5"))
    }

    @Test func offersTheDefaultWithoutAList() {
        let state = AIModelPickerState(defaultModel: "deepseek-flash", models: [], selected: "deepseek-flash")
        #expect(state.options == [.init(id: "deepseek-flash", title: "deepseek-flash", isDefault: true)])
        #expect(state.selection == .model("deepseek-flash"))
    }

    @Test func anUnlistedIDIsCustom() {
        let state = AIModelPickerState(defaultModel: "claude-sonnet-5-5", models: models, selected: "claude-preview-x")
        #expect(state.selection == .custom)
        #expect(state.modelID(for: .custom) == "claude-preview-x")
        #expect(state.modelID(for: .model("claude-opus-5-5")) == "claude-opus-5-5")
    }

    @Test func loadErrorsAreEnglish() {
        #expect(AIModelPickerState.message(for: AIError.unauthorized(.anthropic)) == "Anthropic rejected the API key (401).")
        #expect(AIModelPickerState.message(for: AIError.network("offline")) == "No connection to the provider: offline")
        #expect(AIModelPickerState.message(for: CocoaError(.fileNoSuchFile)) == "The model list could not be loaded.")
    }

    @Test func aCachedListMakesAStoredIDSelectable() {
        var state = AIModelPickerState(defaultModel: "claude-sonnet-5-5", models: [], selected: "claude-opus-5-5")
        #expect(state.selection == .custom)
        state.models = models
        #expect(state.selection == .model("claude-opus-5-5"))
    }
}

@Suite("Fast model")
struct FastModelTests {
    @Test func defaultsPerProvider() {
        #expect(AIProviderKind.anthropic.fastModel(in: []) == "claude-haiku-5-5")
        #expect(AIProviderKind.deepseek.fastModel(in: []) == AIProviderKind.deepseek.defaultModel)
        let list = ["gpt-6.1-terra", "gpt-6.1-mini", "gpt-6.1-nano"].map { AIModelInfo(id: $0, displayName: $0) }
        #expect(AIProviderKind.chatgpt.fastModel(in: list) == "gpt-6.1-nano")
        #expect(AIProviderKind.chatgpt.fastModel(in: Array(list.prefix(2))) == "gpt-6.1-mini")
        #expect(AIProviderKind.chatgpt.fastModel(in: []) == AIProviderKind.chatgpt.defaultModel)
    }

    @Test func storesOnlyAChoiceOtherThanTheDefault() {
        let settings = AISettings(defaults: UserDefaults(suiteName: "fast-\(UUID())")!)
        #expect(settings.fastModel(for: .anthropic, fallback: "claude-haiku-5-5") == "claude-haiku-5-5")
        settings.setFastModel("claude-sonnet-5-5", for: .anthropic, fallback: "claude-haiku-5-5")
        #expect(settings.fastModel(for: .anthropic, fallback: "claude-haiku-5-5") == "claude-sonnet-5-5")
        #expect(settings.model(for: .anthropic) == AIProviderKind.anthropic.defaultModel, "The chat's model stays")
        settings.setFastModel("claude-haiku-5-5", for: .anthropic, fallback: "claude-haiku-5-5")
        #expect(settings.defaults.string(forKey: "AIFastModel.anthropic") == nil)
    }
}
