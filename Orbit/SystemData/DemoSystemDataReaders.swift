import Foundation

/// Screenshots and demos (`-OrbitDemoData YES`): every source reads as allowed, nothing asks iOS.
@MainActor
final class DemoSystemDataReaders: SystemDataReading {
    func access(_ source: Permission) async -> DataAccess { source == .health ? .requested : .granted }
    func request(_ source: Permission) async {}
    func events(in interval: DateInterval) async -> [CalendarEvent] { [] }
    func openReminders() async -> [ReminderItem] { [] }
    func birthdays() async -> [Birthday] { [] }
    func currentLocation() async -> Place? { nil }
    func geocode(_ place: Place) async -> Place { place }
    func battery() -> BatteryStatus { BatteryStatus(level: 0.8, state: .unplugged) }
    func startMotionUpdates(_ update: @escaping @MainActor (MotionActivity) -> Void) {}
    func stopMotionUpdates() {}
}
