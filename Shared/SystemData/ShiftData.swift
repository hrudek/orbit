import Foundation

/// Work shifts: calendar events whose title starts with a shift word (`Früh`, `Spät`, `Nacht`, `Bereitschaft`)
/// or a shift code followed by a time (`S3P 17:00 - 0:30 Uhr`).
public enum ShiftData {
    static let days = 14
    static let stripDays = 7
    static let words = ["Früh", "Spät", "Nacht", "Bereitschaft"]

    public static func window(at date: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: date)
        return DateInterval(start: today, end: calendar.date(byAdding: .day, value: days, to: today) ?? today.addingTimeInterval(Double(days) * 86_400))
    }

    static func kind(of title: String) -> String? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for word in words where title.count >= word.count {
            let head = title.prefix(word.count)
            guard head.lowercased() == word.lowercased() else { continue }
            guard let next = title.dropFirst(word.count).first, next.isLetter else { return String(head) }
        }
        let token = title.prefix { !$0.isWhitespace }
        guard (2...4).contains(token.count),
              token.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }),
              token.contains(where: \.isLetter), token.contains(where: \.isNumber) else { return nil }
        let rest = title.dropFirst(token.count)
        guard rest.first?.isWhitespace == true else { return nil }
        let time = rest.drop { $0.isWhitespace }
        let hours = time.prefix { $0.isASCII && $0.isNumber }
        let minutes = time.dropFirst(hours.count + 1).prefix { $0.isASCII && $0.isNumber }
        guard (1...2).contains(hours.count), time.dropFirst(hours.count).first == ":", minutes.count == 2 else { return nil }
        return String(token)
    }

    public static func points(_ events: [CalendarEvent], at date: Date, calendar: Calendar) -> [String: DataPoint] {
        let today = calendar.startOfDay(for: date)
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: today) ?? today.addingTimeInterval(Double(offset) * 86_400)
        }
        let shifts = events.compactMap { event in kind(of: event.title).map { (kind: $0, event: event) } }
            .filter { $0.event.start < day(days) }
            .sorted { ($0.event.start, $0.event.end, $0.event.title) < ($1.event.start, $1.event.end, $1.event.title) }
        let changes = shifts.flatMap { [$0.event.start, $0.event.end] }.filter { $0 > date } + [day(1)]

        var values: [String: DataValue] = [
            "shift.count7d": .number(Double(shifts.filter { $0.event.start >= today && $0.event.start < day(stripDays) }.count)),
        ]
        for (index, shift) in shifts.filter({ $0.event.end > date }).prefix(SystemDataKey.listLength).enumerated() {
            let slot = SystemDataKey.slot("shift.next", index)
            let startDay = calendar.startOfDay(for: shift.event.start)
            values["\(slot).kind"] = .text(shift.kind)
            values["\(slot).title"] = .text(shift.event.title)
            values["\(slot).start"] = .date(shift.event.start)
            values["\(slot).end"] = .date(shift.event.end)
            values["\(slot).days"] = .number(Double(max(0, calendar.dateComponents([.day], from: today, to: startDay).day ?? 0)))
            values["\(slot).calendar"] = .text(shift.event.calendar)
        }
        for offset in 0..<stripDays {
            if let shift = shifts.first(where: { $0.event.start >= day(offset) && $0.event.start < day(offset + 1) }) {
                values["shift.day\(offset + 1).kind"] = .text(shift.kind)
            }
        }
        return values.mapValues { DataPoint($0, updatedAt: date, expiresAt: changes.min()) }
    }
}
