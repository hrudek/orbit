import Foundation

enum SetupArea: String, CaseIterable, Identifiable {
    case health
    case widgets
    case watch
    case permissions
    case ai
    case executor

    var id: Self { self }

    var title: String {
        switch self {
        case .health: "Health"
        case .widgets: "Widgets"
        case .watch: "Watch"
        case .permissions: "Data Access"
        case .ai: "AI providers"
        case .executor: "Executor"
        }
    }

    var symbol: String {
        switch self {
        case .health: "heart.text.square"
        case .widgets: "square.grid.2x2"
        case .watch: "applewatch"
        case .permissions: "hand.raised.fill"
        case .ai: "sparkles"
        case .executor: "arrow.triangle.2.circlepath"
        }
    }
}

enum OrbitDestination: Hashable {
    /// Home: the clock and the prompt.
    case overview
    case miniApp(String)
    case setup(SetupArea)
    /// The launcher with every mini-app, shortcuts and system pages.
    case apps
    case settings
    /// Settings › one AI provider.
    case aiProvider(AIProviderKind)
    case logs

    var isMiniApp: Bool {
        if case .miniApp = self { true } else { false }
    }

    /// Opens full screen over the pinned sidebar: mini-apps only. Home, Apps and Settings with its pages
    /// keep the sidebar beside them.
    var coversSidebar: Bool { isMiniApp }

    /// Settings or a page pushed inside it, where the sidebar keeps Settings selected.
    var isInSettings: Bool {
        switch self {
        case .settings, .setup, .aiProvider: true
        case .overview, .miniApp, .apps, .logs: false
        }
    }
}

/// Where `orbit://<route>` leads: `overview` (home), `drawer` (home with the drawer open), `prompt` (the prompt
/// sheet), `ask?q=<question>` (the chat with the question sent; without `q` the empty chat), `apps`, `settings`, `logs`, `miniapp/<id>`, `health`, `widgets`, `widgets/<id>` (the mini-app with its widget
/// preview on top), `watch`, `permissions`, `ai`, `executor`. Screenshots pass the same route as `-OrbitRoute`.
struct OrbitRoute: Equatable {
    var destination: OrbitDestination
    var widgetPreview: String?
    /// Opens the drawer over home on top of the destination; where the sidebar can be pinned (inner display,
    /// landscape), shows the pinned sidebar instead.
    var drawer = false
    /// Opens the prompt sheet for a new mini-app.
    var prompt = false
    /// Opens the chat; a non-empty question is sent right away.
    var ask: String?

    init(destination: OrbitDestination, widgetPreview: String? = nil, drawer: Bool = false, prompt: Bool = false,
         ask: String? = nil) {
        self.destination = destination
        self.widgetPreview = widgetPreview
        self.drawer = drawer
        self.prompt = prompt
        self.ask = ask
    }

    /// The navigation path that shows the destination: home is the root, settings pages sit on top of Settings.
    var path: [OrbitDestination] {
        switch destination {
        case .overview: []
        case .setup: [.settings, destination]
        case .aiProvider: [.settings, destination]
        default: [destination]
        }
    }

    init?(url: URL) {
        guard url.scheme == OrbitShared.urlScheme, let host = url.host() else { return nil }
        let id = url.pathComponents.dropFirst().first
        switch (host, id) {
        case ("overview", nil), ("home", nil): self.init(destination: .overview)
        case ("drawer", nil): self.init(destination: .overview, drawer: true)
        case ("prompt", nil): self.init(destination: .overview, prompt: true)
        case ("ask", nil):
            let question = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
            self.init(destination: .overview, ask: question ?? "")
        case ("logs", nil): self.init(destination: .logs)
        case ("apps", nil): self.init(destination: .apps)
        case ("settings", nil): self.init(destination: .settings)
        case ("miniapp", let id?): self.init(destination: .miniApp(id))
        case ("widgets", let id?): self.init(destination: .miniApp(id), widgetPreview: id)
        case (let name, nil):
            guard let area = SetupArea(rawValue: name) else { return nil }
            self.init(destination: .setup(area))
        default: return nil
        }
    }

    init?(route: String) {
        guard let url = URL(string: "\(OrbitShared.urlScheme)://\(route)") else { return nil }
        self.init(url: url)
    }

    /// The prompt field after an `ask` link arrives while another prompt is working: what the user typed stays,
    /// and the question goes on a new line below it.
    static func draft(_ draft: String, adding question: String) -> String {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if question.isEmpty || typed.contains(question) { return draft }
        return typed.isEmpty ? question : typed + "\n" + question
    }
}
