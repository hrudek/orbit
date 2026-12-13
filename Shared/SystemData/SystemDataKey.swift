import Foundation

/// Read-only data keys outside HealthKit: calendar, reminders, birthdays, location, weather, motion
/// and battery. Each source owns one key prefix and always publishes all of its keys at once, so a
/// key it leaves out (fewer events than `calendar.next3.*`) reads as missing.
public enum SystemDataKey {
    public enum Kind: String, Sendable {
        case number, date, text
    }

    public struct Spec: Sendable {
        public let key: String
        public let kind: Kind
        public let summary: String
    }

    public enum Source: String, CaseIterable, Sendable {
        case calendar, reminders, contacts, location, weather, motion, battery

        /// Every key of the source starts with this.
        public var prefix: String {
            switch self {
            case .calendar: "calendar."
            case .reminders: "reminders."
            case .contacts: "contacts."
            case .location: "location."
            case .weather: "weather."
            case .motion: "motion."
            case .battery: "device.battery."
            }
        }

        public static func of(key: String) -> Source? {
            allCases.first { key.hasPrefix($0.prefix) }
        }
    }

    /// `calendar.next`, `calendar.next2`, `calendar.next3`: the n-th entry of a list.
    static func slot(_ base: String, _ index: Int) -> String {
        index == 0 ? base : "\(base)\(index + 1)"
    }

    static let listLength = 3

    public static let specs: [Spec] = calendar + reminders + contacts + location + weather + motion + battery

    static let calendar: [Spec] = (0..<listLength).flatMap { index -> [Spec] in
        let slot = slot("calendar.next", index)
        let nth = index == 0 ? "The next" : "The \(index == 1 ? "second" : "third")"
        return [
            Spec(key: "\(slot).title", kind: .text, summary: "\(nth) timed event that has not ended (today or tomorrow, ongoing included): title."),
            Spec(key: "\(slot).start", kind: .date, summary: "Its start."),
            Spec(key: "\(slot).end", kind: .date, summary: "Its end."),
            Spec(key: "\(slot).location", kind: .text, summary: "Its location, if set."),
            Spec(key: "\(slot).calendar", kind: .text, summary: "The name of its calendar."),
            Spec(key: "\(slot).color", kind: .text, summary: "Its calendar color as `#RRGGBB`."),
        ]
    } + [
        Spec(key: "calendar.today.count", kind: .number, summary: "Events today, all-day events included."),
        Spec(key: "calendar.today.remaining", kind: .number, summary: "Events today that have not ended."),
        Spec(key: "calendar.tomorrow.count", kind: .number, summary: "Events tomorrow."),
        Spec(key: "calendar.freeUntil", kind: .date, summary: "When no timed event is running: the start of the next one (today or tomorrow)."),
        Spec(key: "calendar.busyUntil", kind: .date, summary: "When a timed event is running: the end of it and of the events that follow without a gap."),
    ]

    static let reminders: [Spec] = [
        Spec(key: "reminders.open.count", kind: .number, summary: "Open reminders."),
        Spec(key: "reminders.today.count", kind: .number, summary: "Open reminders due today or earlier (like the Today list)."),
        Spec(key: "reminders.overdue.count", kind: .number, summary: "Open reminders past their due time (a date without time: after that day)."),
    ] + (0..<listLength).flatMap { index -> [Spec] in
        let slot = slot("reminders.next", index)
        return [
            Spec(key: "\(slot).title", kind: .text, summary: index == 0 ? "The open reminder due first (overdue ones first): title." : "The \(index == 1 ? "second" : "third") one: title."),
            Spec(key: "\(slot).due", kind: .date, summary: "Its due date."),
            Spec(key: "\(slot).list", kind: .text, summary: "Its list."),
        ]
    }

    static let contacts: [Spec] = [
        Spec(key: "contacts.birthdays.count", kind: .number, summary: "Birthdays in the next 30 days, today included."),
    ] + (0..<listLength).flatMap { index -> [Spec] in
        let slot = slot("contacts.birthdays.next", index)
        return [
            Spec(key: "\(slot).name", kind: .text, summary: index == 0 ? "The next birthday within 30 days: the contact's name." : "The \(index == 1 ? "second" : "third") one: name."),
            Spec(key: "\(slot).date", kind: .date, summary: "The day of the birthday (29 February is 28 February in other years)."),
            Spec(key: "\(slot).days", kind: .number, summary: "Days until it, 0 is today."),
            Spec(key: "\(slot).age", kind: .number, summary: "The age reached, when the birth year is known."),
        ]
    }

    static let location: [Spec] = [
        Spec(key: "location.place", kind: .text, summary: "The town or city of the last known location."),
        Spec(key: "location.name", kind: .text, summary: "A short address or place name of it."),
        Spec(key: "location.latitude", kind: .number, summary: "Its latitude in degrees."),
        Spec(key: "location.longitude", kind: .number, summary: "Its longitude in degrees."),
        Spec(key: "location.updated", kind: .date, summary: "When it was determined."),
    ]

    static let weather: [Spec] = [
        Spec(key: "weather.temperature", kind: .number, summary: "Temperature this hour in °C (format `unit` shows °C or °F as the region prefers)."),
        Spec(key: "weather.condition", kind: .text, summary: "The condition in German, e.g. `Leichter Regen`."),
        Spec(key: "weather.symbol", kind: .text, summary: "An SF Symbol for the condition (night variants after sunset)."),
        Spec(key: "weather.code", kind: .number, summary: "The WMO weather code."),
        Spec(key: "weather.high", kind: .number, summary: "Today's high in °C."),
        Spec(key: "weather.low", kind: .number, summary: "Today's low in °C."),
        Spec(key: "weather.precipitation", kind: .number, summary: "Today's highest chance of precipitation, 0…1 (format `percent`)."),
        Spec(key: "weather.sunrise", kind: .date, summary: "Today's sunrise."),
        Spec(key: "weather.sunset", kind: .date, summary: "Today's sunset."),
        Spec(key: "weather.updated", kind: .date, summary: "When the forecast was fetched (Open-Meteo, for the last known location)."),
    ]

    static let motion: [Spec] = [
        Spec(key: "motion.activity", kind: .text, summary: "Current activity in German: `Ruhig`, `Gehen`, `Laufen`, `Radfahren`, `Fahren` or `Unbekannt`. Missing 30 minutes after the app last saw it."),
        Spec(key: "motion.activity.symbol", kind: .text, summary: "An SF Symbol for it."),
        Spec(key: "motion.updated", kind: .date, summary: "When the activity was detected."),
    ]

    static let battery: [Spec] = [
        Spec(key: "device.battery.level", kind: .number, summary: "Battery charge, 0…1 (format `percent`)."),
        Spec(key: "device.battery.state", kind: .text, summary: "`Lädt`, `Voll`, `Akku` or `Unbekannt`."),
        Spec(key: "device.battery.charging", kind: .number, summary: "1 while plugged in, else 0."),
    ]
}
