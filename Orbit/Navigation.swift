import Foundation

enum SetupArea: String, CaseIterable, Identifiable {
    case widgets
    case watch
    case keyboard
    case ai

    var id: Self { self }

    var title: String {
        switch self {
        case .widgets: "Widgets"
        case .watch: "Watch"
        case .keyboard: "Tastatur"
        case .ai: "KI-Anbieter"
        }
    }

    var symbol: String {
        switch self {
        case .widgets: "square.grid.2x2"
        case .watch: "applewatch"
        case .keyboard: "keyboard"
        case .ai: "sparkles"
        }
    }
}

enum OrbitDestination: Hashable {
    case overview
    case miniApp(String)
    case setup(SetupArea)
}

/// Where `orbit://<route>` leads: `overview`, `miniapp/<id>`, `widgets`, `widgets/<id>` (the mini-app
/// with its widget preview on top), `watch`, `keyboard`, `ai`. Screenshots pass the same route as `-OrbitRoute`.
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
