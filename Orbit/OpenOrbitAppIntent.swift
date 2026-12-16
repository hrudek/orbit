import AppIntents
import Foundation

struct OrbitAppEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Orbit App" }
    static var defaultQuery: OrbitAppQuery { OrbitAppQuery() }

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct OrbitAppQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [OrbitAppEntity] {
        let installed = try await suggestedEntities()
        return identifiers.compactMap { id in installed.first { $0.id == id } }
    }

    func suggestedEntities() async throws -> [OrbitAppEntity] {
        MiniAppStore.shared.all().filter { !$0.isWidgetOnly }.map { OrbitAppEntity(id: $0.id, name: $0.name) }
    }
}

struct OpenOrbitAppIntent: OpenIntent, TargetContentProvidingIntent {
    static var title: LocalizedStringResource { "Open Orbit App" }

    @Parameter(title: "App")
    var target: OrbitAppEntity
}

struct OrbitAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppIntents.AppShortcut] {
        AppIntents.AppShortcut(intent: OpenOrbitAppIntent(),
                               phrases: ["Open \(\.$target) in \(.applicationName)", "Open an app in \(.applicationName)"],
                               shortTitle: "Open Orbit App", systemImageName: "square.grid.2x2")
    }
}
