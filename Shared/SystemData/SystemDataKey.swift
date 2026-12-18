import Foundation

public enum SystemDataKey {
    public enum Source: String, CaseIterable, Sendable {
        case calendar, shifts, reminders, contacts, location, weather, motion, battery

        public var prefix: String {
            switch self {
            case .calendar: "calendar."
            case .shifts: "shift."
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

    static func slot(_ base: String, _ index: Int) -> String {
        index == 0 ? base : "\(base)\(index + 1)"
    }

    static let listLength = 3
}
