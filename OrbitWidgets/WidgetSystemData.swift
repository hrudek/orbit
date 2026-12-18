import CoreLocation
import Foundation

enum WidgetSystemData {
    static let horizon: TimeInterval = 12 * 60 * 60
    static let maximumEntries = 24

    static func sources(of manifest: MiniAppManifest?) -> Set<SystemDataKey.Source> {
        var sources = Set(manifest?.dataBindings.compactMap(SystemDataKey.Source.of(key:)) ?? [])
        if manifest?.parsedQueries.isEmpty == false { sources.insert(.queries) }
        return sources
    }

    /// The timeline of the app's system data and query values; the snapshots read as the app does (`forApp`).
    /// With `calendars`, every calendar value (calendar, upcoming, shift keys and calendar queries) comes from only
    /// those calendars.
    static func entries(for manifest: MiniAppManifest?, stored: DataSnapshot, at now: Date,
                        calendars: CalendarSelection? = nil) async -> [(Date, DataSnapshot)] {
        guard let manifest else { return [(now, stored)] }
        return await entries(for: sources(of: manifest), app: manifest, stored: stored.keepingQueries(of: manifest.id), at: now,
                             calendars: calendars)
            .map { ($0.0, $0.1.forApp(manifest.id)) }
    }

    private static func entries(for sources: Set<SystemDataKey.Source>, app: MiniAppManifest?, stored: DataSnapshot, at now: Date,
                                calendars: CalendarSelection?) async -> [(Date, DataSnapshot)] {
        guard !sources.isEmpty else { return [(now, stored)] }
        let calendar = Calendar.autoupdatingCurrent
        let reader = EventKitReader()
        let window = DateInterval(start: calendar.startOfDay(for: now), duration: 3 * 86_400)
        let queryWindow = CalendarQuery.window(for: app?.parsedQueries(CalendarQuery.self) ?? [], at: now, calendar: calendar)
        var readWindow = !sources.isDisjoint(with: [.upcoming, .shifts]) ? ShiftData.window(at: now, calendar: calendar) : window
        if let queryWindow, queryWindow.end > readWindow.end { readWindow = queryWindow }
        let events = (!sources.isDisjoint(with: [.calendar, .upcoming, .shifts]) || queryWindow != nil) && EventKitReader.calendarAccess == .granted
            ? reader.events(in: readWindow, calendars: calendars) : nil
        let reminderQueries = app?.parsedQueries(ReminderQuery.self) ?? []
        let reminders = (sources.contains(.reminders) || !reminderQueries.isEmpty) && EventKitReader.reminderAccess == .granted
            ? await reader.openReminders() : nil
        let completedSince = ReminderQuery.completedSince(for: reminderQueries, at: now, calendar: calendar)
        var completed: [ReminderItem] = []
        if reminders != nil, let completedSince { completed = await reader.completedReminders(since: completedSince) }
        let executor = app?.parsedQueries(ExecutorQuery.self).isEmpty == false ? ExecutorQueryStore.shared.load() : nil
        let battery = sources.contains(.battery) ? await MainActor.run { BatteryReader.current() } : nil
        // HealthKit cannot be read while the phone is locked; the queries then keep the values the app stored.
        let healthQueries = HealthQueryRequest(app.map { [$0] } ?? [], at: now, calendar: calendar)
        let health = !healthQueries.isEmpty && HealthReader.isAvailable
            ? await HealthReader().queryInputs(for: healthQueries, now: now, calendar: calendar) : nil
        var cache = SystemDataCacheStore.shared.load()
        if sources.contains(.weather) {
            await refreshWeather(&cache, at: now)
        }

        var entries: [(Date, DataSnapshot)] = []
        var date = now
        while entries.count < maximumEntries {
            var snapshot = stored
            var points = cache.points(at: date, timeZone: calendar.timeZone)
            if let events {
                points[.calendar] = CalendarData.points(events.filter { $0.overlaps(window.start, window.end) }, at: date, calendar: calendar)
                points[.upcoming] = UpcomingData.points(events, at: date, calendar: calendar)
                points[.shifts] = ShiftData.points(events, at: date, calendar: calendar)
            }
            if let reminders { points[.reminders] = ReminderData.points(reminders, at: date, calendar: calendar) }
            if let battery { points[.battery] = battery.points(at: now) }
            if let app, sources.contains(.queries) {
                let inputs = QueryInputs(events: events, health: health, reminders: reminders.map { $0 + completed }, birthdays: cache.birthdays,
                                         executor: executor)
                let queries = MiniAppQueries.points(for: app, inputs: inputs, at: date, calendar: calendar, earlier: stored.points)
                if !queries.isEmpty { points[.queries] = queries }
            }
            snapshot.replace(points.filter { sources.contains($0.key) })
            entries.append((date, snapshot))
            guard let next = snapshot.nextSystemChange(after: date), next < now.addingTimeInterval(horizon) else { break }
            date = next
        }
        return entries
    }

    private static func refreshWeather(_ cache: inout SystemDataCache, at now: Date) async {
        let last = await MainActor.run { () -> (Double, Double)? in
            let manager = CLLocationManager()
            guard manager.isAuthorizedForWidgetUpdates, let location = manager.location else { return nil }
            return (location.coordinate.latitude, location.coordinate.longitude)
        }
        guard let (latitude, longitude) = last ?? cache.place.map({ ($0.latitude, $0.longitude) }),
              cache.weatherIsStale(at: now, latitude: latitude, longitude: longitude),
              let report = try? await WeatherClient().report(latitude: latitude, longitude: longitude, at: now) else { return }
        cache.weather = report
        try? SystemDataCacheStore.shared.save(cache)
    }
}
