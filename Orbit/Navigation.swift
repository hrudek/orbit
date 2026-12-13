import Foundation

enum SetupArea: String, CaseIterable, Identifiable {
    case health
    case widgets
    case watch
    case keyboard
    case permissions
    case ai
    case executor

    var id: Self { self }

    var title: String {
        switch self {
        case .health: "Health"
        case .widgets: "Widgets"
        case .watch: "Watch"
        case .keyboard: "Tastatur"
        case .permissions: "Datenzugriff"
        case .ai: "KI-Anbieter"
        case .executor: "Executor"
        }
    }

    var symbol: String {
        switch self {
        case .health: "heart.text.square"
        case .widgets: "square.grid.2x2"
        case .watch: "applewatch"
        case .keyboard: "keyboard"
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
}

/// Where `orbit://<route>` leads: `overview`, `miniapp/<id>`, `health`, `widgets`, `widgets/<id>` (the mini-app
/// with its widget preview on top), `watch`, `keyboard`, `permissions`, `ai`, `executor`. Screenshots pass the same route as `-OrbitRoute`.
struct OrbitRoute: Equatable {
    var destination: OrbitDestination
    var widgetPreview: String?

    init(destination: OrbitDestination, widgetPreview: String? = nil) {
        self.destination = destination
        self.widgetPreview = widgetPreview
    }

    init?(url: URL) {
        guard url.scheme == OrbitShared.urlScheme, let host = url.host() else { return nil }
        let id = url.pathComponents.dropFirst().first
        switch (host, id) {
        case ("overview", nil): self.init(destination: .overview)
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
}
