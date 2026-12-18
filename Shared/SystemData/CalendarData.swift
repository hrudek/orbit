import Foundation

public struct CalendarEvent: Codable, Hashable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?
    public var calendar: String
    public var color: String?
    /// EventKit's `calendarIdentifier` of the event's calendar.
    public var calendarID: String?

    public init(title: String, start: Date, end: Date, isAllDay: Bool = false, location: String? = nil,
                calendar: String, color: String? = nil, calendarID: String? = nil) {
        self.title = title
        self.start = start
        self.end = max(end, start)
        self.isAllDay = isAllDay
        self.location = location
        self.calendar = calendar
        self.color = color
        self.calendarID = calendarID
    }

    func overlaps(_ start: Date, _ end: Date) -> Bool {
        self.start < end && (self.end > start || (self.start == self.end && self.start >= start))
    }
}

public enum CalendarData {
    public static func window(at date: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: date)
        return DateInterval(start: today, end: calendar.date(byAdding: .day, value: 2, to: today) ?? today.addingTimeInterval(172_800))
    }

    public static func points(_ events: [CalendarEvent], at date: Date, calendar: Calendar) -> [String: DataPoint] {
        let today = calendar.startOfDay(for: date)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        let dayAfter = calendar.date(byAdding: .day, value: 1, to: tomorrow) ?? tomorrow.addingTimeInterval(86_400)
        let timed = events.filter { !$0.isAllDay }
        let upcoming = timed.filter { $0.end > date && $0.start < dayAfter }
            .sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
        let changes = events.flatMap { [$0.start, $0.end] }.filter { $0 > date } + [tomorrow]
        let expiry = changes.min()

        var values: [String: DataValue] = [
            "calendar.today.count": .number(Double(events.filter { $0.overlaps(today, tomorrow) }.count)),
            "calendar.today.remaining": .number(Double(events.filter { $0.overlaps(today, tomorrow) && ($0.end > date || $0.start >= date) }.count)),
            "calendar.tomorrow.count": .number(Double(events.filter { $0.overlaps(tomorrow, dayAfter) }.count)),
        ]
        for (index, event) in upcoming.prefix(SystemDataKey.listLength).enumerated() {
            let slot = SystemDataKey.slot("calendar.next", index)
            values["\(slot).title"] = .text(event.title)
            values["\(slot).start"] = .date(event.start)
            values["\(slot).end"] = .date(event.end)
            values["\(slot).calendar"] = .text(event.calendar)
            if let location = event.location, !location.isEmpty { values["\(slot).location"] = .text(location) }
            if let color = event.color { values["\(slot).color"] = .text(color) }
        }
        if let busyUntil = busyUntil(timed, at: date) {
            values["calendar.busyUntil"] = .date(busyUntil)
        } else if let next = upcoming.first(where: { $0.start > date }) {
            values["calendar.freeUntil"] = .date(next.start)
        }
        return values.mapValues { DataPoint($0, updatedAt: date, expiresAt: expiry) }
    }

    static func busyUntil(_ timed: [CalendarEvent], at date: Date) -> Date? {
        guard var end = timed.filter({ $0.start <= date && $0.end > date }).map(\.end).max() else { return nil }
        while let later = timed.filter({ $0.start <= end && $0.end > end }).map(\.end).max() {
            end = later
        }
        return end
    }
}
