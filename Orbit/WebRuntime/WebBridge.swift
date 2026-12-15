import Foundation

/// A rejected bridge call. The page sees `error.code` and `error.message`; codes are stable API (docs/orbit.d.ts).
struct WebBridgeError: Error, Equatable {
    enum Code: String {
        case permissionDenied = "permission_denied"
        case notFound = "not_found"
        case invalidParams = "invalid_params"
        case rateLimited = "rate_limited"
        case unavailable
        /// The user said no to a confirmation.
        case cancelled
    }

    var code: Code
    var message: String

    init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }

    /// What WebKit hands the page as the rejected promise's message; the bridge script splits it again.
    var reply: String { "\(code.rawValue): \(message)" }
}

/// What a page asks for through `window.orbit`. The page sends JSON text; everything is checked here, the
/// app's identity comes from the web view, never from the message.
enum WebBridgeCall: Equatable {
    case reminders(includeCompleted: Bool, list: String?)
    case calendar(from: Date?, to: Date?, calendar: String?)
    case health(keys: [String])
    case requestHealthAccess
    case createReminder(WebReminderChange)
    case updateReminder(id: String, WebReminderChange)
    case deleteReminder(id: String)
    case createEvent(WebEventChange)
    case updateEvent(id: String, WebEventChange)
    case deleteEvent(id: String)
    case haptic(WebHaptic)
    case close
    case executorCall(path: String, input: JSONValue)
    case executorSearch(JSONValue)
    case executorDescribe([String])

    static let maxBytes = 16 * 1024

    static func parse(_ body: Any?, timeZone: TimeZone) -> Result<WebBridgeCall, WebBridgeError> {
        guard let text = body as? String else { return .failure(WebBridgeError(.invalidParams, "message must be JSON text")) }
        guard text.utf8.count <= maxBytes else { return .failure(WebBridgeError(.invalidParams, "message too large")) }
        guard let message = try? JSONValue.decode(Data(text.utf8)), let method = message["method"]?.string else {
            return .failure(WebBridgeError(.invalidParams, "message must be {method, params}"))
        }
        let params = Params(values: message["params"]?.object ?? [:], method: method, timeZone: timeZone)
        do {
            return .success(try call(method, params))
        } catch let error as WebBridgeError {
            return .failure(error)
        } catch {
            return .failure(WebBridgeError(.invalidParams, "\(method): invalid parameters"))
        }
    }

    private static func call(_ method: String, _ params: Params) throws -> WebBridgeCall {
        switch method {
        case "data.get":
            guard let name = params.values["source"]?.string, let source = WebDataSource(rawValue: name) else {
                let sources = WebDataSource.allCases.map(\.rawValue).joined(separator: ", ")
                throw WebBridgeError(.invalidParams, "source must be one of \(sources)")
            }
            switch source {
            case .reminders:
                try params.only(["source", "includeCompleted", "list"])
                return .reminders(includeCompleted: try params.bool("includeCompleted") ?? false, list: try params.text("list"))
            case .calendar:
                try params.only(["source", "from", "to", "calendar"])
                return .calendar(from: try params.date("from")?.date, to: try params.date("to")?.date, calendar: try params.text("calendar"))
            case .health:
                try params.only(["source", "keys"])
                return .health(keys: try healthKeys(params))
            }
        case "health.requestAccess":
            try params.only([])
            return .requestHealthAccess
        case "reminders.create":
            let change = try reminderChange(params)
            guard let title = change.title, !title.isEmpty else { throw WebBridgeError(.invalidParams, "reminders.create needs a title") }
            return .createReminder(change)
        case "reminders.update":
            try params.only(["id", "patch"])
            return .updateReminder(id: try params.id(), try reminderChange(params.nested("patch")))
        case "reminders.delete":
            try params.only(["id"])
            return .deleteReminder(id: try params.id())
        case "calendar.create":
            let change = try eventChange(params)
            guard let title = change.title, !title.isEmpty else { throw WebBridgeError(.invalidParams, "calendar.create needs a title") }
            guard change.start != nil else { throw WebBridgeError(.invalidParams, "calendar.create needs a start") }
            return .createEvent(change)
        case "calendar.update":
            try params.only(["id", "patch"])
            return .updateEvent(id: try params.id(), try eventChange(params.nested("patch")))
        case "calendar.delete":
            try params.only(["id"])
            return .deleteEvent(id: try params.id())
        case "haptic":
            try params.only(["style"])
            guard let name = params.values["style"]?.string, let style = WebHaptic(rawValue: name) else {
                throw WebBridgeError(.invalidParams, "haptic: style must be one of \(WebHaptic.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            return .haptic(style)
        case "close":
            return .close
        case "executor.call":
            try params.only(["path", "input"])
            let input = params.values["input"] ?? .object([:])
            guard input.object != nil else { throw params.fail("input", "an object") }
            return .executorCall(path: try toolPath(params, params.values["path"], name: "path"), input: input)
        case "executor.search":
            try params.only(["query", "namespace", "limit", "offset"])
            var input: [String: JSONValue] = [:]
            if let query = try params.text("query", max: 500) { input["query"] = .string(query) }
            if let namespace = try params.text("namespace", max: 100) { input["namespace"] = .string(namespace) }
            if let limit = try params.int("limit", in: 1...50) { input["limit"] = .int(limit) }
            if let offset = try params.int("offset", in: 0...10_000) { input["offset"] = .int(offset) }
            return .executorSearch(.object(input))
        case "executor.describe":
            try params.only(["paths"])
            guard let paths = params.values["paths"]?.array, (1...20).contains(paths.count) else {
                throw params.fail("paths", "a list of 1 to 20 tool paths")
            }
            return .executorDescribe(try paths.map { try toolPath(params, $0, name: "paths") })
        default:
            throw WebBridgeError(.notFound, "unknown method \(method)")
        }
    }

    /// 1 to 24 data keys from docs/data-bindings.json that Health or the step counter fills, without repeats.
    private static func healthKeys(_ params: Params) throws -> [String] {
        guard let values = params.values["keys"]?.array, (1...WebDataSource.maxHealthKeys).contains(values.count) else {
            throw params.fail("keys", "a list of 1 to \(WebDataSource.maxHealthKeys) Health keys")
        }
        var keys: [String] = []
        for value in values {
            guard let key = value.string, WebDataSource.isHealthKey(key) else {
                throw params.fail("keys", "Health keys like health.steps.today (unknown: \(value.string ?? "not a string"))")
            }
            if !keys.contains(key) { keys.append(key) }
        }
        return keys
    }

    /// A tool path as `executor.search` returns it: `tools.gmail.readMessage` or `tools["t3-code"].t3_thread_read`.
    private static func toolPath(_ params: Params, _ value: JSONValue?, name: String) throws -> String {
        if let path = value?.string, namespace(of: path) == "executor" {
            throw WebBridgeError(.permissionDenied, "pages cannot call Executor's own tools (tools.executor.*)")
        }
        guard let path = value?.string, path.count <= 300, path.hasPrefix("tools.") || path.hasPrefix("tools["),
              path.count > 7, !path.contains(where: \.isWhitespace) else {
            throw params.fail(name, "a tool path like tools.<app>.<tool>")
        }
        return path
    }

    /// The app a tool path names, lowercased, in either form: `tools.gmail.x` or `tools["gmail"].x` (any quotes and
    /// spaces inside the brackets). nil when it has none.
    static func namespace(of path: String) -> String? {
        guard path.hasPrefix("tools") else { return nil }
        let rest = path.dropFirst("tools".count).drop(while: \.isWhitespace)
        if rest.first == "." {
            let name = rest.dropFirst().drop(while: \.isWhitespace).prefix { $0 != "." && $0 != "[" && !$0.isWhitespace }
            return name.lowercased()
        }
        guard rest.first == "[", let close = rest.firstIndex(of: "]") else { return nil }
        let inner = rest[rest.index(after: rest.startIndex)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
        // An escape could spell any name; treat it as Executor's own.
        if inner.contains("\\") { return "executor" }
        return inner.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`")).lowercased()
    }

    private static func reminderChange(_ params: Params) throws -> WebReminderChange {
        try params.only(["title", "notes", "due", "list", "priority", "completed"])
        var change = WebReminderChange()
        change.title = try params.text("title", max: 1000)
        change.notes = try params.field("notes") { try params.text($0, max: 20_000) }
        change.due = try params.field("due") { try params.date($0) }
        change.list = try params.text("list")
        change.priority = try params.int("priority", in: 0...9)
        change.completed = try params.bool("completed")
        return change
    }

    private static func eventChange(_ params: Params) throws -> WebEventChange {
        try params.only(["title", "start", "end", "allDay", "location", "notes", "calendar"])
        var change = WebEventChange()
        change.title = try params.text("title", max: 1000)
        let start = try params.date("start"), end = try params.date("end")
        change.start = start?.date
        change.end = end?.date
        change.allDay = try params.bool("allDay") ?? start.map { !$0.hasTime }
        change.location = try params.field("location") { try params.text($0, max: 1000) }
        change.notes = try params.field("notes") { try params.text($0, max: 20_000) }
        change.calendar = try params.text("calendar")
        if let start = change.start, let end = change.end, end < start {
            throw WebBridgeError(.invalidParams, "\(params.method): end is before start")
        }
        return change
    }
}

/// Reads typed parameters and names the bad one in the error.
private struct Params {
    var values: [String: JSONValue]
    var method: String
    var timeZone: TimeZone

    func fail(_ name: String, _ expected: String) -> WebBridgeError {
        WebBridgeError(.invalidParams, "\(method): \(name) must be \(expected)")
    }

    func only(_ names: Set<String>) throws {
        if let unknown = values.keys.sorted().first(where: { !names.contains($0) }) {
            throw WebBridgeError(.invalidParams, "\(method): unknown parameter \(unknown)")
        }
    }

    func nested(_ name: String) throws -> Params {
        guard let object = values[name]?.object else { throw fail(name, "an object") }
        return Params(values: object, method: method, timeZone: timeZone)
    }

    func text(_ name: String, max: Int = 200) throws -> String? {
        guard let value = values[name], value != .null else { return nil }
        guard let text = value.string, text.count <= max else { throw fail(name, "a string of at most \(max) characters") }
        return text
    }

    func id() throws -> String {
        guard let id = try text("id", max: 1000), !id.isEmpty else { throw fail("id", "an item's id") }
        return id
    }

    func bool(_ name: String) throws -> Bool? {
        guard let value = values[name], value != .null else { return nil }
        guard let bool = value.bool else { throw fail(name, "true or false") }
        return bool
    }

    func int(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let value = values[name], value != .null else { return nil }
        guard let int = value.int, range.contains(int) else { throw fail(name, "a whole number from \(range.lowerBound) to \(range.upperBound)") }
        return int
    }

    func date(_ name: String) throws -> WebDue? {
        guard let value = values[name], value != .null else { return nil }
        guard let text = value.string, let due = WebDate.parse(text, timeZone: timeZone) else {
            throw fail(name, "an RFC 3339 date-time or YYYY-MM-DD")
        }
        return due
    }

    /// Missing: keep; null: clear; otherwise set.
    func field<Value>(_ name: String, _ read: (String) throws -> Value?) throws -> WebField<Value> {
        guard let value = values[name] else { return .keep }
        if value == .null { return .clear }
        return try read(name).map(WebField.set) ?? .clear
    }
}

/// The feedback `orbit.haptic(style)` plays: an impact, a selection tick or a notification.
enum WebHaptic: String, CaseIterable, Sendable {
    case light, medium, heavy, selection, success, warning, error
}

/// The data a page can read: one source at a time.
enum WebDataSource: String, CaseIterable {
    case calendar, reminders, health
}

extension WebDataSource {
    static let maxHealthKeys = 24

    /// Keys of docs/data-bindings.json that HealthKit or the step counter fills.
    static func isHealthKey(_ key: String) -> Bool {
        switch DataCatalog.binding(for: key)?.source {
        case .steps, .health: true
        default: false
        }
    }

    /// `2026-12-14T11:00:00+01:00`: RFC 3339 with the offset, which `new Date()` reads everywhere.
    static func iso8601(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }
}

/// Answers one page's calls against the live system. One per web view; the app comes from the host.
@MainActor
final class WebBridge {
    let app: MiniAppManifest
    let system: any WebSystem
    /// Asks the user before a delete; true runs it.
    var confirm: @MainActor (WebConfirmation) async -> Bool
    /// Orbit's Executor session while it is connected; nil makes `orbit.executor` reject with `unavailable`.
    var executor: @MainActor () -> WebExecutor? = { nil }
    /// Orbit's Health reads; nil (the render probe, no HealthKit) answers every key with `access: "unavailable"`.
    var health: @MainActor () -> (any WebHealth)? = { nil }
    var now: () -> Date = { .now }
    var calendar: Calendar
    private var limiter = WebBridgeRateLimiter()

    static let maxItems = 500
    static let maxRange: TimeInterval = 400 * 86_400

    enum Outcome: Equatable {
        case reply(JSONValue)
        case haptic(WebHaptic)
        case close
    }

    init(app: MiniAppManifest, system: any WebSystem, calendar: Calendar = .current,
         confirm: @escaping @MainActor (WebConfirmation) async -> Bool) {
        self.app = app
        self.system = system
        self.calendar = calendar
        self.confirm = confirm
    }

    var timeZone: TimeZone { calendar.timeZone }

    func handle(_ body: Any?) async -> Result<Outcome, WebBridgeError> {
        guard limiter.allow(at: now()) else { return .failure(WebBridgeError(.rateLimited, "too many calls, try again in a moment")) }
        let call: WebBridgeCall
        switch WebBridgeCall.parse(body, timeZone: timeZone) {
        case .failure(let error): return .failure(error)
        case .success(let parsed): call = parsed
        }
        do {
            return .success(try await run(call))
        } catch let error as WebBridgeError {
            return .failure(error)
        } catch {
            return .failure(WebBridgeError(.unavailable, "the system did not answer"))
        }
    }

    private func run(_ call: WebBridgeCall) async throws -> Outcome {
        switch call {
        case .close:
            return .close
        case .haptic(let style):
            return .haptic(style)
        case .reminders(let includeCompleted, let list):
            return .reply(try await reminders(includeCompleted: includeCompleted, list: list))
        case .calendar(let from, let to, let name):
            return .reply(try await events(from: from, to: to, calendar: name))
        case .health(let keys):
            return .reply(await healthValues(keys))
        case .requestHealthAccess:
            guard let health = health() else { return .reply(.object(["access": .string("unavailable")])) }
            await health.requestAccess()
            return .reply(.object(["access": .string(Self.access(health.access))]))
        case .createReminder(let change):
            return .reply(WebJSON.json(try await system.createReminder(change), timeZone: timeZone))
        case .updateReminder(let id, let change):
            return .reply(WebJSON.json(try await system.updateReminder(id: id, change), timeZone: timeZone))
        case .deleteReminder(let id):
            let reminder = try await system.reminder(id: id)
            try await ask("“\(reminder.title)” will be deleted.")
            try await system.deleteReminder(id: id)
            return .reply(.object(["deleted": .bool(true), "id": .string(id)]))
        case .createEvent(let change):
            return .reply(WebJSON.json(try await system.createEvent(change), timeZone: timeZone))
        case .updateEvent(let id, let change):
            return .reply(WebJSON.json(try await system.updateEvent(id: id, change), timeZone: timeZone))
        case .deleteEvent(let id):
            let event = try await system.event(id: id)
            try await ask("“\(event.title)” will be deleted from the calendar.")
            try await system.deleteEvent(id: id)
            return .reply(.object(["deleted": .bool(true), "id": .string(id)]))
        case .executorCall(let path, let input):
            return .reply(try await viaExecutor { try await $0.call(path, input: input) })
        case .executorSearch(let input):
            return .reply(try await viaExecutor { try await $0.search(input) })
        case .executorDescribe(let paths):
            return .reply(try await viaExecutor { try await $0.describe(paths) })
        }
    }

    /// Executor's failures in the page's codes: a declined approval is `cancelled`, everything else `unavailable`
    /// with Executor's message.
    private func viaExecutor(_ body: (WebExecutor) async throws -> JSONValue) async throws -> JSONValue {
        guard let executor = executor() else {
            throw WebBridgeError(.unavailable, "Orbit isn’t connected to Executor; connect it in Settings › Executor")
        }
        do {
            return try await body(executor)
        } catch ExecutorError.approvalDeclined {
            throw WebBridgeError(.cancelled, "the user declined the approval in Executor")
        } catch {
            throw WebBridgeError(.unavailable, ExecutorService.message(for: error))
        }
    }

    private func ask(_ message: String) async throws {
        guard await confirm(WebConfirmation(message: message, action: "Delete")) else {
            throw WebBridgeError(.cancelled, "the user did not confirm")
        }
    }

    private func number(_ points: [String: DataPoint], _ key: String) -> JSONValue {
        if case .number(let value)? = points[key]?.value { return .double(value) }
        return .null
    }

    private func date(_ points: [String: DataPoint], _ key: String) -> JSONValue {
        if case .date(let value)? = points[key]?.value { return .string(WebDataSource.iso8601(value, timeZone: timeZone)) }
        return .null
    }

    /// Open reminders soonest first (no due date last), completed ones after them; counts of the open ones.
    private func reminders(includeCompleted: Bool, list: String?) async throws -> JSONValue {
        let items: [WebReminder], lists: [WebList]
        do {
            items = try await system.reminders(includeCompleted: includeCompleted, list: list)
            lists = try await system.reminderLists()
        } catch let error as WebBridgeError where error.code == .permissionDenied {
            return .object([
                "source": .string("reminders"), "access": .string("denied"),
                "counts": .object(["open": .null, "today": .null, "overdue": .null]), "items": .array([]), "lists": .array([]),
            ])
        }
        let open = items.filter { !$0.completed }
        let points = ReminderData.points(open.map {
            ReminderItem(title: $0.title, due: $0.due?.date, dueHasTime: $0.due?.hasTime ?? false, list: $0.list)
        }, at: now(), calendar: calendar)
        let sorted = items.sorted { lhs, rhs in
            if lhs.completed != rhs.completed { return !lhs.completed }
            switch (lhs.due?.date, rhs.due?.date) {
            case let (left?, right?) where left != right: return left < right
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        }
        return .object([
            "source": .string("reminders"), "access": .string("granted"),
            "counts": .object([
                "open": number(points, "reminders.open.count"), "today": number(points, "reminders.today.count"),
                "overdue": number(points, "reminders.overdue.count"),
            ]),
            "items": .array(sorted.prefix(Self.maxItems).map { WebJSON.json($0, timeZone: timeZone) }),
            "lists": .array(lists.map(WebJSON.json)),
        ])
    }

    /// The keys' current values, read from HealthKit on the device first (no network). A key without data, or
    /// one iOS does not let Orbit read (HealthKit never tells which), is null.
    private func healthValues(_ keys: [String]) async -> JSONValue {
        guard let health = health() else {
            return .object(["source": .string("health"), "access": .string("unavailable"),
                            "values": .object(Dictionary(uniqueKeysWithValues: keys.map { ($0, JSONValue.null) }))])
        }
        let context = await health.read(Set(keys))
        var values: [String: JSONValue] = [:]
        for key in keys {
            guard let value = context.value(for: key) else {
                values[key] = .null
                continue
            }
            let raw: JSONValue = switch value {
            case .number(let number): .double(number)
            case .text(let text): .string(text)
            case .date(let date): .string(WebDataSource.iso8601(date, timeZone: timeZone))
            }
            let text = value.number != nil ? context.format(key: key, as: .unit) : context.format(value, as: nil)
            values[key] = .object([
                "value": raw, "text": .string(text),
                "updatedAt": context.snapshot.points[key].map { .string(WebDataSource.iso8601($0.updatedAt, timeZone: timeZone)) } ?? .null,
            ])
        }
        return .object(["source": .string("health"), "access": .string(Self.access(health.access)), "values": .object(values)])
    }

    static func access(_ state: HealthAccessState) -> String {
        switch state {
        case .unavailable: "unavailable"
        case .notRequested: "notRequested"
        case .requested: "requested"
        }
    }

    /// Events overlapping `from`…`to` (default: today and the next 6 days), by start; the counts are about today.
    private func events(from: Date?, to: Date?, calendar name: String?) async throws -> JSONValue {
        let now = now()
        let today = calendar.startOfDay(for: now)
        let start = from ?? today
        let end = to ?? calendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400)
        guard end > start, end.timeIntervalSince(start) <= Self.maxRange else {
            throw WebBridgeError(.invalidParams, "data.get: to must be after from, at most 400 days")
        }
        let window = CalendarData.window(at: now, calendar: calendar)
        let events: [WebEvent], calendars: [WebList]
        do {
            events = try await system.events(from: min(start, window.start), to: max(end, window.end), calendar: name)
            calendars = try await system.calendars()
        } catch let error as WebBridgeError where error.code == .permissionDenied {
            return .object([
                "source": .string("calendar"), "access": .string("denied"),
                "today": .object(["count": .null, "remaining": .null]), "tomorrow": .object(["count": .null]),
                "busyUntil": .null, "freeUntil": .null, "events": .array([]), "calendars": .array([]),
            ])
        }
        let points = CalendarData.points(events.map {
            CalendarEvent(title: $0.title, start: $0.start, end: $0.end, isAllDay: $0.allDay, location: $0.location,
                          calendar: $0.calendar, color: $0.color)
        }, at: now, calendar: calendar)
        let inRange = events.filter { $0.start < end && ($0.end > start || ($0.start == $0.end && $0.start >= start)) }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        return .object([
            "source": .string("calendar"), "access": .string("granted"),
            "today": .object(["count": number(points, "calendar.today.count"), "remaining": number(points, "calendar.today.remaining")]),
            "tomorrow": .object(["count": number(points, "calendar.tomorrow.count")]),
            "busyUntil": date(points, "calendar.busyUntil"), "freeUntil": date(points, "calendar.freeUntil"),
            "events": .array(inRange.prefix(Self.maxItems).map { WebJSON.json($0, timeZone: timeZone) }),
            "calendars": .array(calendars.map(WebJSON.json)),
        ])
    }
}

/// At most `limit` calls in `window` seconds per page.
struct WebBridgeRateLimiter {
    var limit = 60
    var window: TimeInterval = 10
    private var calls: [Date] = []

    mutating func allow(at now: Date) -> Bool {
        calls.removeAll { now.timeIntervalSince($0) >= window }
        guard calls.count < limit else { return false }
        calls.append(now)
        return true
    }
}
