import Foundation

/// A contact's birthday in the Gregorian calendar; `year` is nil when the contact has none.
public struct Birthday: Codable, Hashable, Sendable {
    public var name: String
    public var month: Int
    public var day: Int
    public var year: Int?

    public init(name: String, month: Int, day: Int, year: Int? = nil) {
        self.name = name
        self.month = month
        self.day = day
        self.year = year
    }
}

public struct UpcomingBirthday: Hashable, Sendable {
    public var name: String
    public var date: Date
    public var days: Int
    public var age: Int?
}

public enum BirthdayData {
    public static let window = 30

    /// Birthdays from the day of `date` up to `window` days later, soonest first. A 29 February
    /// birthday falls on 28 February in other years.
    public static func upcoming(_ birthdays: [Birthday], at date: Date, timeZone: TimeZone) -> [UpcomingBirthday] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: date)
        let thisYear = calendar.component(.year, from: today)
        return birthdays.compactMap { birthday -> UpcomingBirthday? in
            guard var next = occurrence(of: birthday, in: thisYear, calendar: calendar) else { return nil }
            var year = thisYear
            if next < today {
                year += 1
                guard let later = occurrence(of: birthday, in: year, calendar: calendar) else { return nil }
                next = later
            }
            guard let days = calendar.dateComponents([.day], from: today, to: next).day, days <= window else { return nil }
            let age = birthday.year.flatMap { $0 > 0 && $0 <= year ? year - $0 : nil }
            return UpcomingBirthday(name: birthday.name, date: next, days: days, age: age)
        }
        .sorted { ($0.days, $0.name) < ($1.days, $1.name) }
    }

    static func occurrence(of birthday: Birthday, in year: Int, calendar: Calendar) -> Date? {
        guard (1...12).contains(birthday.month), birthday.day >= 1,
              let monthStart = calendar.date(from: DateComponents(year: year, month: birthday.month, day: 1)),
              let length = calendar.range(of: .day, in: .month, for: monthStart)?.count,
              birthday.day <= max(length, birthday.month == 2 ? 29 : length) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: birthday.month, day: min(birthday.day, length)))
    }

    /// The `contacts.birthdays.*` keys; they expire at midnight.
    public static func points(_ birthdays: [Birthday], at date: Date, timeZone: TimeZone) -> [String: DataPoint] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        let upcoming = upcoming(birthdays, at: date, timeZone: timeZone)
        var values: [String: DataValue] = ["contacts.birthdays.count": .number(Double(upcoming.count))]
        for (index, birthday) in upcoming.prefix(SystemDataKey.listLength).enumerated() {
            let slot = SystemDataKey.slot("contacts.birthdays.next", index)
            values["\(slot).name"] = .text(birthday.name)
            values["\(slot).date"] = .date(birthday.date)
            values["\(slot).days"] = .number(Double(birthday.days))
            if let age = birthday.age { values["\(slot).age"] = .number(Double(age)) }
        }
        return values.mapValues { DataPoint($0, updatedAt: date, expiresAt: midnight) }
    }
}
