import Foundation

/// The calendar values of an app that shows only some calendars, beside the shared ones of every calendar:
/// `calendar@<app id>.<key>`. `DataSnapshot.withOwnCalendars` reads them back.
public enum AppCalendarData {
    static let storedPrefix = SystemDataKey.Source.appCalendars.prefix
    /// Always present, even without events, so an app with a selection never falls back to the shared values.
    static let marker = "calendar.today.count"

    /// The values of the keys the app reads, from only its calendars.
    public static func points(for app: MiniAppManifest, events: [CalendarEvent], selection: CalendarSelection,
                              at date: Date, calendar: Calendar) -> [String: DataPoint] {
        let events = selection.events(events)
        let window = CalendarData.window(at: date, calendar: calendar)
        let keys = Set(app.dataBindings).union([marker])
        return CalendarData.points(events.filter { $0.overlaps(window.start, window.end) }, at: date, calendar: calendar)
            .merging(UpcomingData.points(events, at: date, calendar: calendar)) { first, _ in first }
            .merging(ShiftData.points(events, at: date, calendar: calendar)) { first, _ in first }
            .filter { keys.contains($0.key) }
            .reduce(into: [:]) { $0[storedPrefix + app.id + "." + $1.key] = $1.value }
    }

    /// The app whose calendar value a snapshot key holds.
    public static func app(ofStoredKey key: String) -> String? {
        guard key.hasPrefix(storedPrefix) else { return nil }
        return key.dropFirst(storedPrefix.count).split(separator: ".", maxSplits: 1).first.map(String.init)
    }
}

extension DataSnapshot {
    /// The snapshot with the app's own calendar values in place of the shared ones, and no other app's.
    func withOwnCalendars(of id: String) -> DataSnapshot {
        let stored = AppCalendarData.storedPrefix, own = stored + id + "."
        var scoped = points.filter { !$0.key.hasPrefix(stored) }
        let ownPoints = points.filter { $0.key.hasPrefix(own) }
        guard !ownPoints.isEmpty else { return DataSnapshot(points: scoped) }
        scoped = scoped.filter { SystemDataKey.Source.of(key: $0.key).map(SystemDataKey.Source.calendarEvents.contains) != true }
        for (key, point) in ownPoints { scoped[String(key.dropFirst(own.count))] = point }
        return DataSnapshot(points: scoped)
    }
}
