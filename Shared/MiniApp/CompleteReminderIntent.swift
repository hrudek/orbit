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

    public init() {}

    public init(id: String) {
        self.id = id
    }

    /// A deleted or already completed reminder stays as it is: the widget may show an older state.
    public func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        let store = EKEventStore()
        if let reminder = store.calendarItem(withIdentifier: id) as? EKReminder, !reminder.isCompleted {
            reminder.isCompleted = true
            try store.save(reminder, commit: true)
        }
        return .result()
    }
}
#endif
