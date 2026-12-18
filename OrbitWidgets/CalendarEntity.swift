import AppIntents
import EventKit

/// An event calendar of the device, for a widget that shows only some calendars. iOS does not tell apps which
/// calendars are hidden in the Calendar app, so the user picks them in the widget's settings.
struct CalendarEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Calendar" }
    static var defaultQuery: CalendarEntityQuery { CalendarEntityQuery() }

    let id: String
    let title: String
    let source: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(source)")
    }

    static func all() -> [CalendarEntity] {
        guard EventKitReader.calendarAccess == .granted else { return [] }
        let choices = EKEventStore().calendars(for: .event)
            .map { CalendarChoice(id: $0.calendarIdentifier, name: $0.title, source: $0.source?.title ?? "") }
            .sorted { ($0.source, $0.name) < ($1.source, $1.name) }
        let titles = CalendarChoice.titles(of: choices)
        return choices.map { CalendarEntity(id: $0.id, title: titles[$0.id] ?? $0.name, source: $0.source) }
    }
}

struct CalendarEntityQuery: EntityQuery {
    func entities(for identifiers: [CalendarEntity.ID]) async throws -> [CalendarEntity] {
        let all = CalendarEntity.all()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func suggestedEntities() async throws -> [CalendarEntity] {
        CalendarEntity.all()
    }
}
