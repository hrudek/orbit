import Foundation

/// `"source": "reminders"`: open reminders, filtered by list, due date, title and priority, and on request
/// recently completed ones. Open ones come first, by due date (overdue ones first, undated ones last), then
/// completed ones, the latest first.
public struct ReminderQuery: QuerySource {
    public enum Filter: String, CaseIterable, Sendable {
        case include, exclude, only
    }

    public enum Priority: String, CaseIterable, Sendable {
        case low, medium, high

        var level: Int {
            switch self {
            case .low: 1
            case .medium: 2
            case .high: 3
            }
        }
    }

    public static let name = "reminders"
    public static let permission: Permission? = .reminders
    public static let fields: [String: DataKey.Kind] = [
        "title": .text, "due": .date, "days": .number, "overdue": .number, "list": .text, "color": .text,
        "priority": .number, "notes": .text, "completed": .number, "completedAt": .date, "matched": .text,
        "id": .text,
    ]
    /// The most characters of `notes`.
    public static let notesLength = 100

    /// Lowercased list names; nil for all lists.
    public var lists: Set<String>?
    /// Reminders of the default list, the one new reminders go to; `only` keeps none while there is no default list.
    public var defaultList: Filter
    /// Keeps open reminders due by the end of the day this many days from today; nil for any due date.
    public var dueWithinDays: Int?
    public var overdue: Filter
    public var undated: Filter
    public var completed: Filter
    public var completedWithinDays: Int
    public var minPriority: Priority?
    /// Title filters as for calendar queries.
    public var titleStartsWith: [CalendarQuery.TitleEntry]?
    public var titleContains: [CalendarQuery.TitleEntry]?
    public var titleExcludes: [CalendarQuery.TitleEntry]?
    public var limit: Int

    public init(params: [String: QueryValue]) throws {
        var reader = QueryParams(params)
        lists = reader.texts("lists", count: 1...20, length: 100).map { Set($0.map { $0.lowercased() }) }
        defaultList = reader.choice("defaultList", default: .include)
        dueWithinDays = params["dueWithinDays"] == nil ? nil : reader.integer("dueWithinDays", in: 0...60, default: 0)
        overdue = reader.choice("overdue", default: .include)
        undated = reader.choice("undated", default: dueWithinDays == nil ? .include : .exclude)
        completed = reader.choice("completed", default: .exclude)
        completedWithinDays = reader.integer("completedWithinDays", in: 0...60, default: 7)
        minPriority = params["minPriority"] == nil ? nil : reader.choice("minPriority", default: Priority.low)
        titleStartsWith = reader.titleEntries("titleStartsWith")
        titleContains = reader.titleEntries("titleContains")
        titleExcludes = reader.titleEntries("titleExcludes")
        limit = reader.integer("limit", in: 1...20, default: 8)
        try reader.finish()
    }

    /// The earliest completion date these queries read; nil when none reads completed reminders.
    public static func completedSince(for queries: [ReminderQuery], at date: Date, calendar: Calendar) -> Date? {
        guard let days = queries.filter({ $0.completed != .exclude }).map(\.completedWithinDays).max() else { return nil }
        let today = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -days, to: today) ?? today.addingTimeInterval(Double(-days) * 86_400)
    }

    func match(_ title: String) -> (passes: Bool, matched: String?) {
        CalendarQuery.match(title, startsWith: titleStartsWith, contains: titleContains, excludes: titleExcludes)
    }

    /// 0 none, 1 low, 2 medium, 3 high, from EventKit's 0 none, 1 to 4 high, 5 medium, 6 to 9 low.
    static func level(_ priority: Int) -> Int {
        switch priority {
        case 1...4: 3
        case 5: 2
        case 6...9: 1
        default: 0
        }
    }

    public func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows? {
        inputs.reminders.map { rows($0, completions: inputs.completions, at: date, calendar: calendar) }
    }

    /// The row of a recent completion stays where it was, with `completed` 1, in place of what EventKit now has for that
    /// reminder: the completed one, or the next occurrence and the completed copy.
    func rows(_ current: [ReminderItem], completions: [ReminderCompletion] = [], at date: Date, calendar: Calendar) -> QueryRows {
        let kept = completed == .only ? [] : completions.filter { $0.hiddenAt > date }
        let reminders = current.filter { reminder in !kept.contains { $0.matches(reminder.id) } } + kept.map(\.item)
        let today = calendar.startOfDay(for: date)
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: today) ?? today.addingTimeInterval(Double(offset) * 86_400)
        }
        let dueBefore = dueWithinDays.map { day($0 + 1) }
        let completedSince = day(-completedWithinDays)
        func keepsOpen(_ reminder: ReminderItem) -> Bool {
            guard completed != .only else { return false }
            guard let due = reminder.due else { return undated != .exclude && overdue != .only }
            if undated == .only { return false }
            if let dueBefore, due >= dueBefore { return false }
            let isOverdue = reminder.overdueAt(calendar: calendar).map { $0 <= date } ?? false
            switch overdue {
            case .include: return true
            case .exclude: return !isOverdue
            case .only: return isOverdue
            }
        }
        func keepsList(_ reminder: ReminderItem) -> Bool {
            if let lists, !lists.contains(reminder.list.lowercased()) { return false }
            switch defaultList {
            case .include: return true
            case .exclude: return !reminder.inDefaultList
            case .only: return reminder.inDefaultList
            }
        }
        func keepsCompleted(_ completedAt: Date) -> Bool {
            completed != .exclude && completedAt >= completedSince
        }
        let matching = reminders.filter { reminder in
            if let completedAt = reminder.completedAt { guard keepsCompleted(completedAt) else { return false } }
            else if !keepsOpen(reminder) { return false }
            guard keepsList(reminder) else { return false }
            if let minPriority, Self.level(reminder.priority) < minPriority.level { return false }
            return match(reminder.title).passes
        }
        .sorted { Self.order($0, $1, at: date, calendar: calendar) }
        let rows = matching.prefix(limit).map { reminder -> [String: DataValue] in
            let completedAt = reminder.completedAt ?? kept.first { $0.item == reminder }?.completedAt
            var row: [String: DataValue] = [
                "title": .text(reminder.title), "list": .text(reminder.list), "priority": .number(Double(Self.level(reminder.priority))),
                "completed": .number(completedAt == nil ? 0 : 1),
            ]
            if let due = reminder.due {
                row["due"] = .date(due)
                row["days"] = .number(Double(calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: due)).day ?? 0))
                let isOverdue = completedAt == nil && (reminder.overdueAt(calendar: calendar).map { $0 <= date } ?? false)
                row["overdue"] = .number(isOverdue ? 1 : 0)
            }
            if let id = reminder.id { row["id"] = .text(id) }
            if let completedAt { row["completedAt"] = .date(completedAt) }
            if let notes = reminder.notes.flatMap(Self.shortNotes) { row["notes"] = .text(notes) }
            if let color = reminder.color { row["color"] = .text(color) }
            if let matched = match(reminder.title).matched { row["matched"] = .text(matched) }
            return row
        }
        let changes = reminders.filter { $0.completedAt == nil }.compactMap { $0.overdueAt(calendar: calendar) }
            + kept.map(\.hiddenAt) + [day(1)]
        return QueryRows(rows: rows, total: matching.count, changes: changes)
    }

    /// Open ones first: overdue ones, then by due date, undated last. Completed ones after them, the latest first.
    static func order(_ lhs: ReminderItem, _ rhs: ReminderItem, at date: Date, calendar: Calendar) -> Bool {
        switch (lhs.completedAt, rhs.completedAt) {
        case (nil, .some): return true
        case (.some, nil): return false
        case let (left?, right?) where left != right: return left > right
        default: break
        }
        func isOverdue(_ reminder: ReminderItem) -> Bool {
            reminder.completedAt == nil && (reminder.overdueAt(calendar: calendar).map { $0 <= date } ?? false)
        }
        let (leftOverdue, rightOverdue) = (isOverdue(lhs), isOverdue(rhs))
        if leftOverdue != rightOverdue { return leftOverdue }
        switch (lhs.due, rhs.due) {
        case let (left?, right?) where left != right: return left < right
        case (.some, nil): return true
        case (nil, .some): return false
        default: break
        }
        let (left, right) = (level(lhs.priority), level(rhs.priority))
        if left != right { return left > right }
        return lhs.title < rhs.title
    }

    /// The first non-empty line, at most `notesLength` characters.
    static func shortNotes(_ notes: String) -> String? {
        guard let line = notes.split(whereSeparator: \.isNewline).lazy.map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty }) else { return nil }
        return line.count > notesLength ? String(line.prefix(notesLength - 1)) + "…" : line
    }
}
