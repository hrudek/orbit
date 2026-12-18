import Foundation

/// `"source": "calendar"`: the events of the next `days` days (today included), filtered by calendar, title and
/// all-day, sorted by day with all-day events first, then by start.
public struct CalendarQuery: QuerySource {
    public enum AllDay: String, CaseIterable, Sendable {
        case include, exclude, only
    }

    public enum Start: String, CaseIterable, Sendable {
        /// Events that have not ended, running ones included.
        case now
        /// Every event of today and later, ended ones too.
        case today
    }

    public static let name = "calendar"
    public static let permission: Permission? = .calendar
    public static let fields: [String: DataKey.Kind] = [
        "title": .text, "start": .date, "end": .date, "allDay": .number, "days": .number,
        "location": .text, "calendar": .text, "color": .text, "matched": .text,
    ]
    public var days: Int
    /// Lowercased calendar names; nil for all calendars.
    public var calendars: Set<String>?
    /// Title filters as written, each with its folded form (`QueryText.fold`).
    public var titleStartsWith: [TitleEntry]?
    public var titleContains: [TitleEntry]?
    public var titleExcludes: [TitleEntry]?
    public var allDay: AllDay
    public var limit: Int
    public var startsFrom: Start

    public init(params: [String: QueryValue]) throws {
        var reader = QueryParams(params)
        days = reader.integer("days", in: 1...60, default: 14)
        calendars = reader.texts("calendars", count: 1...20, length: 100).map { Set($0.map { $0.lowercased() }) }
        titleStartsWith = reader.titleEntries("titleStartsWith")
        titleContains = reader.titleEntries("titleContains")
        titleExcludes = reader.titleEntries("titleExcludes")
        allDay = reader.choice("allDay", default: .include)
        limit = reader.integer("limit", in: 1...20, default: 8)
        startsFrom = reader.choice("startsFrom", default: .now)
        try reader.finish()
    }

    public struct TitleEntry: Sendable, Equatable {
        public let text: String
        let folded: [Unicode.Scalar]
    }

    static func entries(_ texts: [String]?) -> [TitleEntry]? {
        texts?.map { TitleEntry(text: $0, folded: QueryText.fold($0)) }
    }

    /// Whether a title passes the filters, and the entry it matched: of titleStartsWith first, else of titleContains,
    /// each the first in its list that matches.
    func match(_ title: String) -> (passes: Bool, matched: String?) {
        Self.match(title, startsWith: titleStartsWith, contains: titleContains, excludes: titleExcludes)
    }

    /// The same for any source's title filters.
    static func match(_ title: String, startsWith titleStartsWith: [TitleEntry]?, contains titleContains: [TitleEntry]?,
                      excludes titleExcludes: [TitleEntry]?) -> (passes: Bool, matched: String?) {
        let folded = QueryText.fold(title)
        let start = titleStartsWith?.first { QueryText.startsWith(folded, $0.folded) }
        let contained = titleContains?.first { QueryText.contains(folded, $0.folded) }
        if titleStartsWith != nil, start == nil { return (false, nil) }
        if titleContains != nil, contained == nil { return (false, nil) }
        if titleExcludes?.contains(where: { QueryText.contains(folded, $0.folded) }) == true { return (false, nil) }
        return (true, (start ?? contained)?.text)
    }

    /// The events to read for these queries: from the start of today over the most days any of them asks for.
    public static func window(for queries: [CalendarQuery], at date: Date, calendar: Calendar) -> DateInterval? {
        guard let days = queries.map(\.days).max() else { return nil }
        let today = calendar.startOfDay(for: date)
        return DateInterval(start: today, end: calendar.date(byAdding: .day, value: days, to: today) ?? today.addingTimeInterval(Double(days) * 86_400))
    }

    public func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows? {
        inputs.events.map { rows($0, at: date, calendar: calendar) }
    }

    func rows(_ events: [CalendarEvent], at date: Date, calendar: Calendar) -> QueryRows {
        let today = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: days, to: today) ?? today.addingTimeInterval(Double(days) * 86_400)
        let from = startsFrom == .now ? date : today
        let matching = events.filter { event in
            guard event.overlaps(from, end) else { return false }
            switch allDay {
            case .include: break
            case .exclude: if event.isAllDay { return false }
            case .only: if !event.isAllDay { return false }
            }
            if let calendars, !calendars.contains(event.calendar.lowercased()) { return false }
            return match(event.title).passes
        }
        .map { (day: calendar.startOfDay(for: $0.start), event: $0) }
        .sorted {
            ($0.day, $0.event.isAllDay ? 0 : 1, $0.event.start, $0.event.end, $0.event.title)
                < ($1.day, $1.event.isAllDay ? 0 : 1, $1.event.start, $1.event.end, $1.event.title)
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        let rows = matching.prefix(limit).map { item -> [String: DataValue] in
            let event = item.event
            var row: [String: DataValue] = [
                "title": .text(event.title), "start": .date(event.start), "end": .date(event.end),
                "allDay": .number(event.isAllDay ? 1 : 0), "calendar": .text(event.calendar),
                "days": .number(Double(max(0, calendar.dateComponents([.day], from: today, to: item.day).day ?? 0))),
            ]
            if let location = event.location, !location.isEmpty { row["location"] = .text(location) }
            if let color = event.color { row["color"] = .text(color) }
            if let matched = match(event.title).matched { row["matched"] = .text(matched) }
            return row
        }
        let changes = events.flatMap { [$0.start, $0.end] } + [tomorrow]
        return QueryRows(rows: rows, total: matching.count, changes: changes)
    }
}

extension QueryParams {
    public static let emptyTitleEntry = "must hold texts with more than white space and accents"

    /// A title filter: 1 to 20 texts of 1 to 40 characters, each with more than white space once folded.
    mutating func titleEntries(_ name: String) -> [CalendarQuery.TitleEntry]? {
        guard let entries = CalendarQuery.entries(texts(name, count: 1...20, length: 40, noun: "texts")) else { return nil }
        guard entries.allSatisfy({ $0.folded.contains { !$0.properties.isWhitespace } }) else {
            fail(name, Self.emptyTitleEntry)
            return nil
        }
        return entries
    }
}
