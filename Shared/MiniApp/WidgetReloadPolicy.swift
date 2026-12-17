import Foundation

// WidgetKit grants a daily reload budget.
public struct WidgetReloadPolicy: Sendable {
    public var minimumInterval: TimeInterval

    public init(minimumInterval: TimeInterval = 15 * 60) {
        self.minimumInterval = minimumInterval
    }

    public func shouldReload(from reloaded: DataSnapshot?, at reloadedAt: Date?, to current: DataSnapshot,
                             now: Date, force: Bool = false) -> Bool {
        guard let reloaded, let reloadedAt else { return true }
        let old = DataContext(snapshot: reloaded, date: now)
        let new = DataContext(snapshot: current, date: now)
        let keys = Set(reloaded.points.keys).union(current.points.keys).subtracting([DataKey.stepsUpdated])
        guard keys.contains(where: { old.value(for: $0) != new.value(for: $0) }) else { return false }
        if force || now.timeIntervalSince(reloadedAt) >= minimumInterval {
            return true
        }
        let goal = MiniAppOperand.binding(DataKey.stepsGoal)
        let steps = MiniAppOperand.binding(DataKey.stepsToday)
        return old.fraction(value: steps, goal: goal) < 1 && new.fraction(value: steps, goal: goal) >= 1
    }
}

/// Timeline dates for widgets that read the clock (revision 2.4): date functions change at midnight, which every
/// timeline already has; `hour()` needs an entry every full hour, and `minute()` or a time of day from `now` shown
/// with its time one every minute.
public enum WidgetClock {
    /// The clock the manifest's widgets read, the finest of all their expressions.
    public static func clock(of widgets: MiniAppWidgets) -> MiniAppExpression.Clock {
        MiniAppWidgetFamily.allCases.compactMap { widgets[$0] }.flatMap(\.allNodes).map(\.clock).max() ?? .none
    }

    /// The start of the next local day: the calendar's, so a day that starts at 01:00 (the clock skips midnight)
    /// starts there, and a 23- or 25-hour day ends where it does.
    public static func nextDay(after now: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86_400)
    }

    /// Entry dates after `now` and before `end`: every full hour for `.hour`, every minute up to the next full hour
    /// for `.minute`.
    public static func dates(for clock: MiniAppExpression.Clock, after now: Date, before end: Date, calendar: Calendar) -> [Date] {
        let unit: Calendar.Component
        switch clock {
        case .none, .day: return []
        case .hour: unit = .hour
        case .minute: unit = .minute
        }
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let limit = clock == .minute ? min(end, hourStart.addingTimeInterval(3600)) : end
        var dates: [Date] = []
        var date = calendar.dateInterval(of: unit, for: now)?.end ?? end
        while date < limit, dates.count < 60 {
            dates.append(date)
            date = calendar.date(byAdding: unit, value: 1, to: date) ?? limit
        }
        if clock == .minute, limit < end { dates.append(limit) }
        return dates
    }

    /// The entries with one more at each date, holding the snapshot of the entry before it.
    public static func entries(_ entries: [(Date, DataSnapshot)], adding dates: [Date]) -> [(Date, DataSnapshot)] {
        guard let first = entries.first else { return entries }
        var merged = entries
        for date in dates where date > first.0 && !entries.contains(where: { $0.0 == date }) {
            let snapshot = entries.last { $0.0 <= date }?.1 ?? first.1
            merged.append((date, snapshot))
        }
        return merged.sorted { $0.0 < $1.0 }
    }
}
