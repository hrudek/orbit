import CoreLocation
import Foundation

/// Non-Health keys for a widget's entries. Calendar, reminders and battery are read directly; birthdays,
/// place and weather come from the app's cache (the widget fetches the weather itself when it is stale).
/// Values change at known moments (an event starts, an hour of the forecast ends), so each of those
/// gets its own entry.
enum WidgetSystemData {
    static let horizon: TimeInterval = 12 * 60 * 60
    static let maximumEntries = 24

    static func sources(of manifest: MiniAppManifest?) -> Set<SystemDataKey.Source> {
        Set(manifest?.dataBindings.compactMap(SystemDataKey.Source.of(key:)) ?? [])
    }

    /// Snapshots from `now` on, each with the moment it starts; just `stored` when the manifest binds no system key.
    static func entries(for sources: Set<SystemDataKey.Source>, stored: DataSnapshot, at now: Date) async -> [(Date, DataSnapshot)] {
        guard !sources.isEmpty else { return [(now, stored)] }
        let calendar = Calendar.autoupdatingCurrent
        let reader = EventKitReader()
        let window = DateInterval(start: calendar.startOfDay(for: now), duration: 3 * 86_400)
        let events = sources.contains(.calendar) && EventKitReader.calendarAccess == .granted ? reader.events(in: window) : nil
        let reminders = sources.contains(.reminders) && EventKitReader.reminderAccess == .granted ? await reader.openReminders() : nil
        let battery = sources.contains(.battery) ? await MainActor.run { BatteryReader.current() } : nil
        var cache = SystemDataCacheStore.shared.load()
        if sources.contains(.weather) {
            await refreshWeather(&cache, at: now)
        }

        var entries: [(Date, DataSnapshot)] = []
        var date = now
        while entries.count < maximumEntries {
            var snapshot = stored
            var points = cache.points(at: date, timeZone: calendar.timeZone)
            if let events { points[.calendar] = CalendarData.points(events, at: date, calendar: calendar) }
            if let reminders { points[.reminders] = ReminderData.points(reminders, at: date, calendar: calendar) }
            if let battery { points[.battery] = battery.points(at: now) }
            snapshot.replace(points.filter { sources.contains($0.key) })
            entries.append((date, snapshot))
            guard let next = snapshot.nextSystemChange(after: date), next < now.addingTimeInterval(horizon) else { break }
            date = next
        }
        return entries
    }

    /// Where the widget may use location itself (`NSWidgetWantsLocation`) it takes the system's last
    /// known position, else the app's last place.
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
