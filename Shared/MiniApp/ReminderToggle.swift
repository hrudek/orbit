#if os(iOS)
import EventKit

/// Completes a reminder and takes that back. Taps run one after the other, so a double tap completes and undoes.
actor ReminderToggle {
    static let shared = ReminderToggle(completions: .shared)

    private let completions: ReminderCompletionStore
    private var last: Task<Void, any Error>?

    init(completions: ReminderCompletionStore) {
        self.completions = completions
    }

    func tap(id: String, due: Date?, completed: Bool) async throws {
        let task = Task { [last] in
            _ = await last?.result
            try await self.run(id: id, due: due, completed: completed)
        }
        last = task
        try await task.value
    }

    private func run(id: String, due: Date?, completed: Bool) async throws {
        let reader = EventKitReader()
        let reminder = reader.store.calendarItem(withIdentifier: id) as? EKReminder
        let item = reminder.map { EventKitReader.item($0, defaultList: reader.store.defaultCalendarForNewReminders()?.calendarIdentifier) }
        let now = Date.now
        switch ReminderTapEffect.of(id: id, due: due, completed: completed, reminder: item, recent: try completions.recent(at: now), at: now) {
        case .complete:
            guard let reminder, let item, let completion = try await Self.complete(reminder, item, in: reader) else { return }
            try completions.add(completion)
        case .undo(let completion):
            try Self.undo(completion, in: reader.store)
            try completions.remove(completion, at: now)
        case .refresh:
            break
        }
    }

    /// nil when the completion cannot be undone: a repeating reminder whose completed copy is not found.
    private static func complete(_ reminder: EKReminder, _ item: ReminderItem, in reader: EventKitReader) async throws -> ReminderCompletion? {
        let (due, start, alarms) = (reminder.dueDateComponents, reminder.startDateComponents, (reminder.alarms ?? []).map(\.saved))
        let occurrences = reminder.recurrenceRules?.first?.recurrenceEnd.flatMap { $0.occurrenceCount > 0 ? $0.occurrenceCount : nil }
        let since = Date.now.addingTimeInterval(-60)
        let earlier = reminder.hasRecurrenceRules ? Set(await reader.completedReminders(since: since).map(\.id)) : []
        reminder.isCompleted = true
        try reader.store.save(reminder, commit: true)
        if reminder.isCompleted { return ReminderCompletion(item: item, completedAt: .now) }
        let copy = await reader.completedReminders(since: since)
            .first { !earlier.contains($0.id) && $0.title == item.title && $0.due == item.due }
        guard let copyID = copy?.id else { return nil }
        let series = ReminderCompletion.Series(copyID: copyID, nextDue: reminder.dueDate, due: due, start: start, alarms: alarms,
                                               occurrences: occurrences)
        return ReminderCompletion(item: item, completedAt: .now, series: series)
    }

    /// Does nothing when the reminder changed since: it is open again, or its series moved on.
    private static func undo(_ completion: ReminderCompletion, in store: EKEventStore) throws {
        guard let id = completion.item.id, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        guard let series = completion.series else {
            guard reminder.isCompleted else { return }
            reminder.isCompleted = false
            try store.save(reminder, commit: true)
            return
        }
        guard !reminder.isCompleted, reminder.dueDate == series.nextDue,
              let copy = store.calendarItem(withIdentifier: series.copyID) as? EKReminder, copy.isCompleted else { return }
        reminder.startDateComponents = series.start
        reminder.dueDateComponents = series.due
        var missing = series.alarms
        for alarm in reminder.alarms ?? [] {
            if let index = missing.firstIndex(of: alarm.saved) { missing.remove(at: index) } else { reminder.removeAlarm(alarm) }
        }
        for date in missing.compactMap(\.date) { reminder.addAlarm(EKAlarm(absoluteDate: date)) }
        if let occurrences = series.occurrences, let rule = reminder.recurrenceRules?.first {
            reminder.recurrenceRules = [rule.ending(after: occurrences)]
        }
        try store.save(reminder, commit: false)
        try store.remove(copy, commit: false)
        try store.commit()
    }
}

extension EKAlarm {
    fileprivate var saved: ReminderCompletion.Alarm {
        .init(date: absoluteDate, offset: relativeOffset, place: structuredLocation?.title)
    }
}

extension EKRecurrenceRule {
    /// A new rule: EventKit does not save a changed `recurrenceEnd` of an existing one.
    fileprivate func ending(after occurrences: Int) -> EKRecurrenceRule {
        EKRecurrenceRule(recurrenceWith: frequency, interval: interval, daysOfTheWeek: daysOfTheWeek, daysOfTheMonth: daysOfTheMonth,
                         monthsOfTheYear: monthsOfTheYear, weeksOfTheYear: weeksOfTheYear, daysOfTheYear: daysOfTheYear,
                         setPositions: setPositions, end: EKRecurrenceEnd(occurrenceCount: occurrences))
    }
}
#endif
