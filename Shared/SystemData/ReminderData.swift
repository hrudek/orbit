import Foundation

/// An open (not completed) reminder.
public struct ReminderItem: Codable, Hashable, Sendable {
    public var title: String
    /// For a reminder without a time, the start of its day.
    public var due: Date?
    public var dueHasTime: Bool
    public var list: String

    public init(title: String, due: Date?, dueHasTime: Bool, list: String) {
        self.title = title
        self.due = due
        self.dueHasTime = dueHasTime
        self.list = list
    }

    /// When the reminder becomes overdue: its time, or the end of its day.
    func overdueAt(calendar: Calendar) -> Date? {
        guard let due else { return nil }
        if dueHasTime { return due }
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: due))
    }
}

public enum ReminderData {
    /// The `reminders.*` keys at `date`; they expire when the next reminder becomes overdue, or at midnight.
    public static func points(_ reminders: [ReminderItem], at date: Date, calendar: Calendar) -> [String: DataPoint] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date.addingTimeInterval(86_400)
        let overdueTimes = reminders.compactMap { $0.overdueAt(calendar: calendar) }
        let expiry = (overdueTimes.filter { $0 > date } + [tomorrow]).min()
        let due = reminders.compactMap { reminder in reminder.due.map { (reminder, $0) } }
            .sorted { ($0.1, $0.0.title) < ($1.1, $1.0.title) }

        var values: [String: DataValue] = [
            "reminders.open.count": .number(Double(reminders.count)),
            "reminders.today.count": .number(Double(due.filter { $0.1 < tomorrow }.count)),
            "reminders.overdue.count": .number(Double(overdueTimes.filter { $0 <= date }.count)),
        ]
        for (index, (reminder, dueDate)) in due.prefix(SystemDataKey.listLength).enumerated() {
            let slot = SystemDataKey.slot("reminders.next", index)
            values["\(slot).title"] = .text(reminder.title)
            values["\(slot).due"] = .date(dueDate)
            values["\(slot).list"] = .text(reminder.list)
        }
        return values.mapValues { DataPoint($0, updatedAt: date, expiresAt: expiry) }
    }
}
