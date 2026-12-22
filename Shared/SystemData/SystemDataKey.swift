import Foundation

public enum SystemDataKey {
    public enum Source: String, CaseIterable, Sendable {
        case calendar, upcoming, shifts, reminders, contacts, location, weather, motion, battery, queries, appCalendars

        /// The sources computed from calendar events.
        public static let calendarEvents: Set<Source> = [.calendar, .upcoming, .shifts]

        public var prefix: String {
            switch self {
            case .calendar: "calendar."
            case .upcoming: "calendar.upcoming"
            case .shifts: "shift."
            case .reminders: "reminders."
            case .contacts: "contacts."
            case .location: "location."
            case .weather: "weather."
            case .motion: "motion."
            case .battery: "device.battery."
            case .queries: "query@"
            case .appCalendars: "calendar@"
            }
        }

        public static func of(key: String) -> Source? {
            allCases.filter { key.hasPrefix($0.prefix) }.max { $0.prefix.count < $1.prefix.count }
        }
    }

    static func slot(_ base: String, _ index: Int) -> String {
        index == 0 ? base : "\(base)\(index + 1)"
    }

    static let listLength = 3
}
