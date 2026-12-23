#if os(iOS)
import AppIntents
import EventKit
import WidgetKit

/// Completes the reminder of a tapped widget component (`completeReminder`) without opening Orbit, then reloads the
/// widgets so its row disappears.
public struct CompleteReminderIntent: AppIntent {
    public static var title: LocalizedStringResource { "Complete Reminder" }
    public static var isDiscoverable: Bool { false }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "Reminder") public var id: String

    /// The due date the widget shows for it.
    @Parameter(title: "Due") public var due: Date?

    public init() {}

    public init(id: String, due: Date?) {
        self.id = id
        self.due = due
    }

    /// A deleted or already completed reminder, or a later occurrence than the widget shows, stays as it is.
    public func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        let store = EKEventStore()
        if let reminder = store.calendarItem(withIdentifier: id) as? EKReminder, !reminder.isCompleted,
           ReminderData.isShown(due: reminder.dueDate, shown: due) {
            reminder.isCompleted = true
            try store.save(reminder, commit: true)
        }
        return .result()
    }
}

extension EKReminder {
    var dueDate: Date? {
        dueDateComponents.flatMap { ($0.calendar ?? .current).date(from: $0) }
    }
}
#endif
