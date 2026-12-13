import Foundation

/// Read-only data keys outside HealthKit; their definitions are in `docs/data-bindings.json`. Each
/// source owns one key prefix and always publishes all of its keys at once, so a key it leaves out
/// (fewer events than `calendar.next3.*`) reads as missing.
public enum SystemDataKey {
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
}
