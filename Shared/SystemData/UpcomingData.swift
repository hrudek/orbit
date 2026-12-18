import Foundation

/// The next events of all calendars in the next 14 days (today included), work shifts left out.
public enum UpcomingData {
    static let listLength = 8

    public static func points(_ events: [CalendarEvent], at date: Date, calendar: Calendar) -> [String: DataPoint] {
        let today = calendar.startOfDay(for: date)
        let window = ShiftData.window(at: date, calendar: calendar)
        let upcoming = events.filter { $0.end > date && $0.start < window.end && ShiftData.kind(of: $0.title) == nil }
            .map { (day: calendar.startOfDay(for: $0.start), event: $0) }
            .sorted {
                ($0.day, $0.event.isAllDay ? 0 : 1, $0.event.start, $0.event.end, $0.event.title)
                    < ($1.day, $1.event.isAllDay ? 0 : 1, $1.event.start, $1.event.end, $1.event.title)
            }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        let changes = upcoming.flatMap { [$0.event.start, $0.event.end] }.filter { $0 > date } + [tomorrow]

        var values: [String: DataValue] = ["calendar.upcoming.count": .number(Double(upcoming.count))]
        for (index, item) in upcoming.prefix(listLength).enumerated() {
            let slot = "calendar.upcoming\(index + 1)"
            let event = item.event
            values["\(slot).title"] = .text(event.title)
            values["\(slot).start"] = .date(event.start)
            values["\(slot).end"] = .date(event.end)
            values["\(slot).allDay"] = .number(event.isAllDay ? 1 : 0)
            values["\(slot).days"] = .number(Double(max(0, calendar.dateComponents([.day], from: today, to: item.day).day ?? 0)))
            values["\(slot).calendar"] = .text(event.calendar)
            if let location = event.location, !location.isEmpty { values["\(slot).location"] = .text(location) }
            if let color = event.color { values["\(slot).color"] = .text(color) }
        }
        return values.mapValues { DataPoint($0, updatedAt: date, expiresAt: changes.min()) }
    }
}
