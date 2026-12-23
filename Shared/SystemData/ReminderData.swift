import Foundation

public struct ReminderItem: Codable, Hashable, Sendable {
    public var title: String
    public var due: Date?
    public var dueHasTime: Bool
    public var list: String
    /// EventKit's: 0 none, 1 to 4 high, 5 medium, 6 to 9 low.
    public var priority: Int
    public var notes: String?
    /// The place of its location alarm, else its own location, one line.
    public var location: String?
    /// The list's color, `#RRGGBB`.
    public var color: String?
    /// When it was completed; nil while it is open.
    public var completedAt: Date?
    /// EventKit's calendarItemIdentifier.
    public var id: String?
    /// Whether its list is the one new reminders go to, whatever the lists are called.
    public var inDefaultList: Bool

    public init(title: String, due: Date?, dueHasTime: Bool, list: String, priority: Int = 0, notes: String? = nil,
                location: String? = nil, color: String? = nil, completedAt: Date? = nil, id: String? = nil, inDefaultList: Bool = false) {
        self.title = title
        self.due = due
        self.dueHasTime = dueHasTime
        self.list = list
        self.priority = priority
        self.notes = notes
        self.location = location
        self.color = color
        self.completedAt = completedAt
        self.id = id
        self.inDefaultList = inDefaultList
    }

    func overdueAt(calendar: Calendar) -> Date? {
        guard let due else { return nil }
        if dueHasTime { return due }
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: due))
    }
}

public enum ReminderData {
    /// The first text that is not blank, cut to its first line that is not.
    static func location(alarmPlaces: [String?], own: String?) -> String? {
        (alarmPlaces + [own]).lazy.compactMap { $0.flatMap(firstLine) }.first
    }

    static func firstLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    /// Whether a reminder due at `due` is still the occurrence a widget shows: a repeating one keeps its id when it
    /// moves to its next date. Without a shown date there is nothing to compare; a repeating reminder always has one.
    static func isShown(due: Date?, shown: Date?) -> Bool {
        shown == nil || shown == due
    }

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
