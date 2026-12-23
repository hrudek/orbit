import CoreGraphics
import EventKit

final class EventKitReader: @unchecked Sendable {
    let store = EKEventStore()

    static var calendarAccess: DataAccess { DataAccess(EKEventStore.authorizationStatus(for: .event)) }
    static var reminderAccess: DataAccess { DataAccess(EKEventStore.authorizationStatus(for: .reminder)) }

    /// The events of every calendar, or with `selection` only of those calendars.
    func events(in interval: DateInterval, calendars selection: CalendarSelection? = nil) -> [CalendarEvent] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        let events = store.events(matching: predicate).map { event in
            CalendarEvent(title: event.title ?? "", start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                          location: event.location, calendar: event.calendar?.title ?? "",
                          color: event.calendar?.cgColor.flatMap(Self.hex), calendarID: event.calendar?.calendarIdentifier)
        }
        return selection?.events(events) ?? events
    }

    func calendarChoices() -> [CalendarChoice] {
        guard Self.calendarAccess == .granted else { return [] }
        return store.calendars(for: .event)
            .map { CalendarChoice(id: $0.calendarIdentifier, name: $0.title, source: $0.source?.title ?? "") }
            .sorted { ($0.source, $0.name) < ($1.source, $1.name) }
    }

    func openReminders() async -> [ReminderItem] {
        await reminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil))
    }

    func completedReminders(since start: Date) async -> [ReminderItem] {
        await reminders(matching: store.predicateForCompletedReminders(withCompletionDateStarting: start, ending: nil, calendars: nil))
    }

    private func reminders(matching predicate: NSPredicate) async -> [ReminderItem] {
        let defaultList = store.defaultCalendarForNewReminders()?.calendarIdentifier
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: (reminders ?? []).map { Self.item($0, defaultList: defaultList) })
            }
        }
    }

    static func item(_ reminder: EKReminder, defaultList: String?) -> ReminderItem {
        ReminderItem(title: reminder.title ?? "", due: reminder.dueDate, dueHasTime: reminder.dueDateComponents?.hour != nil,
                     list: reminder.calendar?.title ?? "", priority: reminder.priority, notes: reminder.notes,
                     location: ReminderData.location(alarmPlaces: (reminder.alarms ?? []).map { $0.structuredLocation?.title },
                                                     own: reminder.location),
                     color: reminder.calendar?.cgColor.flatMap(Self.hex),
                     completedAt: reminder.isCompleted ? reminder.completionDate ?? .distantPast : nil,
                     id: reminder.calendarItemIdentifier,
                     inDefaultList: defaultList != nil && reminder.calendar?.calendarIdentifier == defaultList)
    }

    static func hex(_ color: CGColor) -> String? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let rgb = color.converted(to: space, intent: .defaultIntent, options: nil)?.components, rgb.count >= 3 else { return nil }
        let bytes = rgb.prefix(3).map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return "#" + bytes.map { String(format: "%02X", $0) }.joined()
    }
}

extension DataAccess {
    init(_ status: EKAuthorizationStatus) {
        switch status {
        case .fullAccess: self = .granted
        case .writeOnly: self = .writeOnly
        case .notDetermined: self = .notDetermined
        case .restricted: self = .restricted
        default: self = .denied
        }
    }
}
