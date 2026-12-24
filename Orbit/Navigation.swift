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
        case .permissions: "hand.raised"
        case .ai: "sparkles"
        case .executor: "arrow.triangle.2.circlepath"
        }
    }
}

/// A pushed page. Every navigation stack of the app can show each of them.
enum OrbitPage: Hashable, Sendable {
    case info(String)
    case widgets(String)
    /// The idea for a new app, or for a change of the app with this ID.
    case describe(String?)
    case brief(String?)
    case importFile
    case importReview
    case builds
    case build(UUID)
    case setup(SetupArea)
    case aiProvider(AIProviderKind)
    case logs
}

struct OrbitRoute: Equatable, Sendable {
    enum Destination: Equatable, Sendable {
        case board
        case library
        case describe(String)
        case settings([OrbitPage])
        case miniApp(String)
        case widgets(String)
        case standalone(String)
    }

    var destination: Destination

    var standaloneAppID: String? {
        if case .standalone(let id) = destination { id } else { nil }
    }

    init(destination: Destination) {
        self.destination = destination
    }

    init?(url: URL) {
        guard url.scheme == OrbitShared.urlScheme, let host = url.host() else { return nil }
        let id = url.pathComponents.dropFirst().first
        switch (host, id) {
        case ("overview", nil), ("home", nil): destination = .board
        case ("apps", nil), ("drawer", nil): destination = .library
        case ("prompt", nil): destination = .describe("")
        case ("ask", nil):
            let question = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
            destination = .describe(question ?? "")
        case ("settings", nil): destination = .settings([])
        case ("logs", nil): destination = .settings([.logs])
        case ("app", let id?):
            guard MiniAppValidator.isValidID(id), url.path(percentEncoded: false) == "/\(id)" else { return nil }
            destination = .standalone(id)
        case ("miniapp", let id?): destination = .miniApp(id)
        case ("widgets", let id?): destination = .widgets(id)
        case (let name, nil):
            guard let area = SetupArea(rawValue: name) else { return nil }
            destination = .settings([.setup(area)])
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
