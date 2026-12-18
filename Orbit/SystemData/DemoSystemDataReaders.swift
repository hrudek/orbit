import Foundation

@MainActor
final class DemoSystemDataReaders: SystemDataReading {
    func access(_ source: Permission) async -> DataAccess { source == .health ? .requested : .granted }
    func request(_ source: Permission) async {}
    func events(in interval: DateInterval) async -> [CalendarEvent] { [] }
    func openReminders() async -> [ReminderItem] { [] }
    func completedReminders(since start: Date) async -> [ReminderItem] { [] }
    func birthdays() async -> [Birthday] { [] }
    func currentLocation() async -> Place? { nil }
    func geocode(_ place: Place) async -> Place { place }
    func battery() -> BatteryStatus { BatteryStatus(level: 0.8, state: .unplugged) }
    func startMotionUpdates(_ update: @escaping @MainActor (MotionActivity) -> Void) {}
    func stopMotionUpdates() {}

    static func weather(at date: Date, locale: Locale = .autoupdatingCurrent) -> [SystemDataKey.Source: [String: DataPoint]] {
        let place = Place(latitude: 50.12, longitude: 10.34, locality: "Elmsted", name: "Elmsted", updatedAt: date)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 2, day: 5, hour: 16))!
        let samples: [(Double, Int)] = [(10, 1), (9, 3), (8, 3), (7, 1), (7, 3), (7, 3)]
        let hours = samples.enumerated().map { index, sample in
            WeatherReport.Hour(start: start.addingTimeInterval(Double(index) * 3600), temperature: sample.0,
                               code: sample.1, isDay: index == 0, precipitation: nil)
        }
        let day = WeatherReport.Day(start: calendar.startOfDay(for: start), high: 11, low: 7, precipitation: nil,
                                    sunrise: nil, sunset: nil)
        let report = WeatherReport(latitude: place.latitude, longitude: place.longitude, fetchedAt: date, hours: hours, days: [day])
        let weather = WeatherData.points(report, at: start, timeZone: calendar.timeZone, locale: locale)
        return [.location: place.points, .weather: weather.mapValues { DataPoint($0.value, updatedAt: date) }]
    }
}
