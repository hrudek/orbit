import Foundation

/// The calendars a widget shows, picked in its settings by `calendarIdentifier`; no pick shows every calendar.
public struct CalendarSelection: Hashable, Sendable {
    public var calendarIDs: Set<String>

    /// `nil` for no pick, so a widget configured before the setting existed keeps every calendar.
    public init?(_ calendarIDs: [String]?) {
        guard let calendarIDs, !calendarIDs.isEmpty else { return nil }
        self.calendarIDs = Set(calendarIDs)
    }

    public func events(_ events: [CalendarEvent]) -> [CalendarEvent] {
        events.filter { $0.calendarID.map(calendarIDs.contains) ?? false }
    }
}

/// A calendar of the device as the widget's calendar picker lists it.
public struct CalendarChoice: Hashable, Sendable {
    public var id: String
    public var name: String
    /// The account the calendar belongs to, such as iCloud or a Google address.
    public var source: String

    public init(id: String, name: String, source: String) {
        self.id = id
        self.name = name
        self.source = source
    }

    /// The name, with the account added where another calendar has the same name (two holiday calendars), so a
    /// widget's settings tell them apart.
    public static func titles(of choices: [CalendarChoice]) -> [String: String] {
        let counts = Dictionary(choices.map { ($0.name, 1) }, uniquingKeysWith: +)
        return Dictionary(choices.map { choice in
            (choice.id, counts[choice.name, default: 0] > 1 && !choice.source.isEmpty ? "\(choice.name) (\(choice.source))" : choice.name)
        }, uniquingKeysWith: { first, _ in first })
    }
}
