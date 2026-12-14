import Foundation

/// A rejected bridge call. The page sees `error.code` and `error.message`; codes are stable API (docs/orbit.d.ts).
struct WebBridgeError: Error, Equatable {
    enum Code: String {
        case permissionDenied = "permission_denied"
        case notFound = "not_found"
        case invalidParams = "invalid_params"
        case rateLimited = "rate_limited"
        case unavailable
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
    case dataGet(source: WebDataSource)
    case close

    static let maxBytes = 4096

    static func parse(_ body: Any?) -> Result<WebBridgeCall, WebBridgeError> {
        guard let text = body as? String else { return .failure(WebBridgeError(.invalidParams, "message must be JSON text")) }
        guard text.utf8.count <= maxBytes else { return .failure(WebBridgeError(.invalidParams, "message too large")) }
        guard let message = try? JSONValue.decode(Data(text.utf8)), let method = message["method"]?.string else {
            return .failure(WebBridgeError(.invalidParams, "message must be {method, params}"))
        }
        switch method {
        case "data.get":
            guard let params = message["params"]?.object else {
                return .failure(WebBridgeError(.invalidParams, "data.get takes {source}"))
            }
            guard let name = params["source"]?.string, let source = WebDataSource(rawValue: name) else {
                let sources = WebDataSource.allCases.map(\.rawValue).joined(separator: ", ")
                return .failure(WebBridgeError(.invalidParams, "source must be one of \(sources)"))
            }
            if let unknown = params.keys.sorted().first(where: { $0 != "source" }) {
                return .failure(WebBridgeError(.invalidParams, "unknown parameter \(unknown)"))
            }
            return .success(.dataGet(source: source))
        case "close":
            return .success(.close)
        default:
            return .failure(WebBridgeError(.notFound, "unknown method \(method)"))
        }
    }
}

/// The data a page can read, as a whole: one source at a time, not single keys.
enum WebDataSource: String, CaseIterable {
    case calendar, reminders

    /// A page reads a source when its manifest lists one of the source's keys in `dataBindings`
    /// (e.g. `calendar.today.count`). The OS permission still applies: without it the values are null.
    func isDeclared(by app: MiniAppManifest) -> Bool {
        app.dataBindings.contains { $0.hasPrefix(rawValue + ".") }
    }

    /// The source's current values as the page gets them (shapes in docs/orbit.d.ts). Missing and expired
    /// values are null; dates are ISO 8601 with the device's offset.
    func result(_ context: DataContext) -> JSONValue {
        func value(_ key: String) -> JSONValue {
            switch context.value(for: key) {
            case .number(let number)?: .double(number)
            case .text(let text)?: .string(text)
            case .date(let date)?: .string(Self.iso8601(date, timeZone: context.timeZone))
            case nil: .null
            }
        }
        func slots(_ prefix: String, fields: [String]) -> JSONValue {
            .array((0..<3).compactMap { index in
                let slot = index == 0 ? prefix : "\(prefix)\(index + 1)"
                guard context.value(for: "\(slot).title") != nil else { return nil }
                return .object(Dictionary(uniqueKeysWithValues: fields.map { ($0, value("\(slot).\($0)")) }))
            })
        }
        switch self {
        case .calendar:
            return .object([
                "source": .string(rawValue),
                "today": .object(["count": value("calendar.today.count"), "remaining": value("calendar.today.remaining")]),
                "tomorrow": .object(["count": value("calendar.tomorrow.count")]),
                "freeUntil": value("calendar.freeUntil"),
                "busyUntil": value("calendar.busyUntil"),
                "events": slots("calendar.next", fields: ["title", "start", "end", "location", "calendar", "color"]),
            ])
        case .reminders:
            return .object([
                "source": .string(rawValue),
                "counts": .object([
                    "open": value("reminders.open.count"),
                    "today": value("reminders.today.count"),
                    "overdue": value("reminders.overdue.count"),
                ]),
                "items": slots("reminders.next", fields: ["title", "due", "list"]),
            ])
        }
    }
}

extension WebDataSource {
    /// `2026-12-14T11:00:00+01:00`: RFC 3339 with the offset, which `new Date()` reads everywhere.
    static func iso8601(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }
}

/// Answers one page's calls. One per web view; the app and its data come from the host.
struct WebBridge {
    var app: MiniAppManifest
    var limiter = WebBridgeRateLimiter()

    enum Outcome: Equatable {
        case reply(JSONValue)
        case close
    }

    mutating func handle(_ body: Any?, context: DataContext, now: Date = .now) -> Result<Outcome, WebBridgeError> {
        guard limiter.allow(at: now) else { return .failure(WebBridgeError(.rateLimited, "too many calls, try again in a moment")) }
        switch WebBridgeCall.parse(body) {
        case .failure(let error):
            return .failure(error)
        case .success(.close):
            return .success(.close)
        case .success(.dataGet(let source)):
            guard source.isDeclared(by: app) else {
                return .failure(WebBridgeError(.permissionDenied, "add a \(source.rawValue).* key to dataBindings to read \(source.rawValue)"))
            }
            return .success(.reply(source.result(context)))
        }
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
