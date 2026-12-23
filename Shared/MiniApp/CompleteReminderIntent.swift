#if os(iOS)
import AppIntents
import EventKit
import WidgetKit

/// Completes the reminder of a tapped widget component (`completeReminder`) without opening Orbit, or undoes that within
/// a few seconds, then reloads the widgets.
public struct CompleteReminderIntent: AppIntent {
    public static var title: LocalizedStringResource { "Complete Reminder" }
    public static var isDiscoverable: Bool { false }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "Reminder") public var id: String

    /// The due date the widget shows for it.
    @Parameter(title: "Due") public var due: Date?

    /// Whether the widget shows it as completed.
    @Parameter(title: "Completed", default: false) public var completed: Bool

    public init() {}

    public init(id: String, due: Date?, completed: Bool) {
        self.id = id
        self.due = due
        self.completed = completed
    }

    public func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        try await ReminderToggle.shared.tap(id: id, due: due, completed: completed)
        return .result()
    }
}

extension EKReminder {
    var dueDate: Date? {
        dueDateComponents.flatMap { ($0.calendar ?? .current).date(from: $0) }
    }
}
#endif
