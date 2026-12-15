import Foundation

/// A due date: with a time, or a whole day (then `date` is the start of that day).
struct WebDue: Equatable, Sendable {
    var date: Date
    var hasTime: Bool
}

struct WebReminder: Equatable, Sendable {
    var id: String
    var title: String
    var notes: String?
    var due: WebDue?
    /// 0 none, 1 high … 9 low (EventKit's scale).
    var priority: Int
    var list: String
    var color: String?
    var completed: Bool
    var completedAt: Date?
}

struct WebEvent: Equatable, Sendable {
    /// The occurrence: one id per occurrence of a repeating event.
    var id: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var location: String?
    var notes: String?
    var calendar: String
    var color: String?
    var recurring: Bool
}

/// A reminder list or a calendar.
struct WebList: Equatable, Sendable {
    var title: String
    var color: String?
    var isDefault: Bool
}

/// One field of a change: left alone, cleared (`null`) or set.
enum WebField<Value: Equatable & Sendable>: Equatable, Sendable {
    case keep, clear, set(Value)
}

/// A new reminder or a patch: nil fields stay as they are (a new reminder gets defaults).
struct WebReminderChange: Equatable, Sendable {
    var title: String?
    var notes: WebField<String> = .keep
    var due: WebField<WebDue> = .keep
    var list: String?
    var priority: Int?
    var completed: Bool?
}

struct WebEventChange: Equatable, Sendable {
    var title: String?
    var start: Date?
    var end: Date?
    var allDay: Bool?
    var location: WebField<String> = .keep
    var notes: WebField<String> = .keep
    var calendar: String?
}

/// Reminders and calendar for web apps, live. Implementations ask for access when it was never asked for and
/// throw `WebBridgeError` (`permission_denied`, `not_found`, `invalid_params`, `unavailable`).
protocol WebSystem: Sendable {
    func reminders(includeCompleted: Bool, list: String?) async throws -> [WebReminder]
    func reminderLists() async throws -> [WebList]
    func reminder(id: String) async throws -> WebReminder
    func createReminder(_ change: WebReminderChange) async throws -> WebReminder
    func updateReminder(id: String, _ change: WebReminderChange) async throws -> WebReminder
    func deleteReminder(id: String) async throws

    func events(from: Date, to: Date, calendar: String?) async throws -> [WebEvent]
    func calendars() async throws -> [WebList]
    func event(id: String) async throws -> WebEvent
    func createEvent(_ change: WebEventChange) async throws -> WebEvent
    func updateEvent(id: String, _ change: WebEventChange) async throws -> WebEvent
    func deleteEvent(id: String) async throws
}

/// Health for `orbit.data.get({ source: "health", keys })`: the keys, providers and permission layouts use.
@MainActor
protocol WebHealth: AnyObject {
    var access: HealthAccessState { get }
    /// Reads `keys` from HealthKit on the device now, watches them for changes, and returns Orbit's values.
    func read(_ keys: Set<String>) async -> DataContext
    /// Orbit's Health request: iOS shows its sheet once per new type.
    func requestAccess() async
}

/// What a destructive call asks the user before it runs.
struct WebConfirmation: Equatable, Sendable {
    static let question = "Do you really want to do this?"
    var message: String
    var action: String
}

// MARK: JSON

enum WebJSON {
    static func json(_ reminder: WebReminder, timeZone: TimeZone) -> JSONValue {
        .object([
            "id": .string(reminder.id), "title": .string(reminder.title), "notes": reminder.notes.map(JSONValue.string) ?? .null,
            "due": reminder.due.map { .string(WebDataSource.iso8601($0.date, timeZone: timeZone)) } ?? .null,
            "dueHasTime": reminder.due.map { .bool($0.hasTime) } ?? .null,
            "priority": .int(reminder.priority), "list": .string(reminder.list), "color": reminder.color.map(JSONValue.string) ?? .null,
            "completed": .bool(reminder.completed),
            "completedAt": reminder.completedAt.map { .string(WebDataSource.iso8601($0, timeZone: timeZone)) } ?? .null,
        ])
    }

    static func json(_ event: WebEvent, timeZone: TimeZone) -> JSONValue {
        .object([
            "id": .string(event.id), "title": .string(event.title),
            "start": .string(WebDataSource.iso8601(event.start, timeZone: timeZone)),
            "end": .string(WebDataSource.iso8601(event.end, timeZone: timeZone)),
            "allDay": .bool(event.allDay), "location": event.location.map(JSONValue.string) ?? .null,
            "notes": event.notes.map(JSONValue.string) ?? .null, "calendar": .string(event.calendar),
            "color": event.color.map(JSONValue.string) ?? .null, "recurring": .bool(event.recurring),
        ])
    }

    static func json(_ list: WebList) -> JSONValue {
        .object(["title": .string(list.title), "color": list.color.map(JSONValue.string) ?? .null, "default": .bool(list.isDefault)])
    }
}

/// Dates a page sends: RFC 3339 with or without fractional seconds (`toISOString()`), or `YYYY-MM-DD` for a day.
enum WebDate {
    static func parse(_ text: String, timeZone: TimeZone) -> WebDue? {
        if text.count == 10, let day = day(text, timeZone: timeZone) { return WebDue(date: day, hasTime: false) }
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return WebDue(date: date, hasTime: true) }
        }
        return nil
    }

    private static func day(_ text: String, timeZone: TimeZone) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }
}

/// An event's id as pages see it, `<eventIdentifier>|<start in Unix seconds>`: one per occurrence of a repeating event.
enum WebEventID {
    static func make(identifier: String, start: Date) -> String {
        "\(identifier)|\(Int(start.timeIntervalSince1970))"
    }

    static func parse(_ id: String) -> (identifier: String, start: Date)? {
        guard let split = id.lastIndex(of: "|"), let seconds = Int(id[id.index(after: split)...]) else { return nil }
        let identifier = String(id[..<split])
        guard !identifier.isEmpty, seconds.magnitude < 1 << 40 else { return nil }
        return (identifier, Date(timeIntervalSince1970: TimeInterval(seconds)))
    }
}
