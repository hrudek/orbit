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
    case overview
    case miniApp(String)
    case setup(SetupArea)
    case apps
    case settings
    case aiProvider(AIProviderKind)
    case transparentWidgets
    case logs

    var isMiniApp: Bool {
        if case .miniApp = self { true } else { false }
    }

    var coversSidebar: Bool { isMiniApp }

    var isInSettings: Bool {
        switch self {
        case .settings, .setup, .aiProvider, .transparentWidgets: true
        case .overview, .miniApp, .apps, .logs: false
        }
    }
}

struct OrbitRoute: Equatable {
    var destination: OrbitDestination
    private(set) var standaloneAppID: String?
    var widgetPreview: String?
    var drawer = false
    var prompt = false
    var ask: String?

    init(destination: OrbitDestination, widgetPreview: String? = nil, drawer: Bool = false, prompt: Bool = false,
         ask: String? = nil) {
        self.destination = destination
        self.widgetPreview = widgetPreview
        self.drawer = drawer
        self.prompt = prompt
        self.ask = ask
    }

    var path: [OrbitDestination] {
        switch destination {
        case .overview: []
        case .setup: [.settings, destination]
        case .aiProvider: [.settings, destination]
        case .transparentWidgets: [.settings, .setup(.widgets), destination]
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
        case ("app", let id?):
            guard MiniAppValidator.isValidID(id), url.path(percentEncoded: false) == "/\(id)" else { return nil }
            self.init(destination: .overview)
            standaloneAppID = id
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

    static func draft(_ draft: String, adding question: String) -> String {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if question.isEmpty || typed.contains(question) { return draft }
        return typed.isEmpty ? question : typed + " " + question
    }
}

struct OrbitLaunch: Equatable {
    enum Shell {
        case unmounted, initial, afterStandalone
    }

    private(set) var shell = Shell.unmounted
    private(set) var appID: String?
    var pendingURL: URL?

    var awaitingRoute: Bool { shell == .unmounted && appID == nil }
    var overlayAppID: String? { shell == .unmounted ? nil : appID }

    init(connectionURL: URL? = nil) {
        guard let connectionURL else { return }
        appID = OrbitRoute(url: connectionURL)?.standaloneAppID
        if appID == nil { shell = .initial }
    }

    mutating func finishLaunching() {
        if awaitingRoute { shell = .initial }
    }

    mutating func open(_ url: URL) {
        let route = OrbitRoute(url: url)
        if let id = route?.standaloneAppID {
            openApp(id)
        } else if route != nil || url.isFileURL {
            closeApp()
            pendingURL = url
        }
    }

    mutating func closeApp() {
        if shell == .unmounted { shell = appID == nil ? .initial : .afterStandalone }
        appID = nil
    }

    mutating func openApp(_ id: String) {
        guard MiniAppValidator.isValidID(id) else { return }
        appID = id
        pendingURL = nil
    }

    func app(in installed: [MiniAppManifest]) -> MiniAppManifest? {
        installed.first { $0.id == appID && !$0.isWidgetOnly }
    }
}
