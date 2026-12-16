import AppIntents

/// A calibrated Home Screen position, for widgets with a wallpaper background. WidgetKit does not tell a widget
/// where it is, so the user picks the position in the widget's settings.
struct WallpaperSlotEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Position" }
    static var defaultQuery: WallpaperSlotQuery { WallpaperSlotQuery() }

    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }

    static func all() -> [WallpaperSlotEntity] {
        let slots = WidgetWallpaperStore.shared.load().slots
        let titles = WidgetWallpaperStore.titles(of: slots)
        return slots.map { WallpaperSlotEntity(id: $0.id, title: titles[$0.id] ?? $0.name) }
    }
}

struct WallpaperSlotQuery: EntityQuery {
    func entities(for identifiers: [WallpaperSlotEntity.ID]) async throws -> [WallpaperSlotEntity] {
        let all = WallpaperSlotEntity.all()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func suggestedEntities() async throws -> [WallpaperSlotEntity] {
        WallpaperSlotEntity.all()
    }
}
