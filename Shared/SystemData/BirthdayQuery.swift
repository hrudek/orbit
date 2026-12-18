import Foundation

/// `"source": "birthdays"`: the contacts' birthdays of the next `days` days (today included), the soonest first.
public struct BirthdayQuery: QuerySource {
    public static let name = "birthdays"
    public static let permission: Permission? = .contacts
    public static let fields: [String: DataKey.Kind] = ["name": .text, "date": .date, "days": .number, "age": .number]
    public var days: Int
    public var limit: Int

    public init(params: [String: QueryValue]) throws {
        var reader = QueryParams(params)
        days = reader.integer("days", in: 1...366, default: 30)
        limit = reader.integer("limit", in: 1...20, default: 8)
        try reader.finish()
    }

    public func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows? {
        inputs.birthdays.map { rows($0, at: date, calendar: calendar) }
    }

    func rows(_ birthdays: [Birthday], at date: Date, calendar: Calendar) -> QueryRows {
        let upcoming = BirthdayData.upcoming(birthdays, at: date, timeZone: calendar.timeZone, within: days - 1)
        let rows = upcoming.prefix(limit).map { birthday -> [String: DataValue] in
            var row: [String: DataValue] = [
                "name": .text(birthday.name), "date": .date(birthday.date), "days": .number(Double(birthday.days)),
            ]
            if let age = birthday.age { row["age"] = .number(Double(age)) }
            return row
        }
        let today = calendar.startOfDay(for: date)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        return QueryRows(rows: rows, total: upcoming.count, changes: [tomorrow])
    }
}
