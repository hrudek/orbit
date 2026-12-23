import Foundation

/// A JSON value in a query's parameters.
public enum QueryValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case text(String)
    case list([QueryValue])
    case object([String: QueryValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .text(value)
        } else if let value = try? container.decode([QueryValue].self) {
            self = .list(value)
        } else {
            self = .object(try container.decode([String: QueryValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        case .list(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

/// One entry of a manifest's `queries`: `{ "source": "calendar", …parameters }`.
public struct MiniAppQuery: Codable, Hashable, Sendable {
    public var source: String?
    public var params: [String: QueryValue]

    public init(source: String, params: [String: QueryValue] = [:]) {
        self.source = source
        self.params = params
    }

    public init(from decoder: any Decoder) throws {
        var fields = try [String: QueryValue](from: decoder)
        if case .text(let source)? = fields.removeValue(forKey: "source") { self.source = source } else { source = nil }
        params = fields
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = params
        if let source { fields["source"] = .text(source) }
        try fields.encode(to: encoder)
    }
}

/// What is wrong with a query's parameters, each by the parameter it names.
public struct QueryProblems: Error, Sendable {
    public struct Problem: Hashable, Sendable {
        public var param: String
        public var message: String
    }

    public var problems: [Problem]
}

/// The rows a list query has at a date: at most its limit, `total` counts every match.
public struct QueryRows: Sendable {
    public var rows: [[String: DataValue]]
    public var total: Int
    /// When the rows can change on their own, such as an event starting or ending.
    public var changes: [Date]
    /// Values of the whole query, read as `query.<name>.<field>`, such as a health series' total.
    public var summary: [String: DataValue]

    public init(rows: [[String: DataValue]], total: Int, changes: [Date], summary: [String: DataValue] = [:]) {
        self.rows = rows
        self.total = total
        self.changes = changes
        self.summary = summary
    }
}

/// The data a query source reads; nil while it cannot be read (no permission, not loaded).
public struct QueryInputs: Sendable {
    public var events: [CalendarEvent]?
    public var health: HealthQueryInputs?
    /// Open reminders and the completed ones `ReminderQuery.completedSince` asks for.
    public var reminders: [ReminderItem]?
    /// The completions whose rows a widget still shows.
    public var completions: [ReminderCompletion]
    public var birthdays: [Birthday]?
    /// What the app last fetched for executor queries, by `ExecutorQuery.cacheKey`.
    public var executor: [String: ExecutorQueryResult]?

    public init(events: [CalendarEvent]? = nil, health: HealthQueryInputs? = nil, reminders: [ReminderItem]? = nil,
                completions: [ReminderCompletion] = [], birthdays: [Birthday]? = nil, executor: [String: ExecutorQueryResult]? = nil) {
        self.events = events
        self.health = health
        self.reminders = reminders
        self.completions = completions
        self.birthdays = birthdays
        self.executor = executor
    }
}

/// A kind of query: one `source` value. A source reads its parameters, names its fields and computes rows from
/// the inputs. Register it in `MiniAppQueries.sources`.
public protocol QuerySource: Sendable {
    static var name: String { get }
    static var fields: [String: DataKey.Kind] { get }
    /// The fields of the whole query, `query.<name>.<field>`; none by default.
    static var summary: [String: DataKey.Kind] { get }
    /// The access the source reads, which Orbit asks for when it installs an app with such a query.
    static var permission: Permission? { get }
    /// Throws `QueryProblems`.
    init(params: [String: QueryValue]) throws
    /// The most rows the query exposes: slots 1 to `limit`.
    var limit: Int { get }
    func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows?
    /// The kind of a row field (nil: known only once the rows are read), or why the query has no such field.
    func fieldKind(_ field: String) -> Result<DataKey.Kind?, MiniAppQueries.KeyProblem>
    /// The kind of `query.<name>.<value>` besides count and total, or why there is none; nil when the source has no
    /// such value. Default: `summary`.
    func valueKind(_ value: String) -> Result<DataKey.Kind?, MiniAppQueries.KeyProblem>?
}

extension QuerySource {
    public func fieldKind(_ field: String) -> Result<DataKey.Kind?, MiniAppQueries.KeyProblem> {
        guard let kind = Self.fields[field] else {
            let fields = Self.fields.keys.sorted().joined(separator: ", ")
            return .failure(.init(message: "\(Self.name) queries have no field \"\(field)\"; use one of \(fields)"))
        }
        return .success(kind)
    }

    public func valueKind(_ value: String) -> Result<DataKey.Kind?, MiniAppQueries.KeyProblem>? {
        Self.summary[value].map { .success($0) }
    }

    public static var summary: [String: DataKey.Kind] { [:] }
}

/// A source in the registry.
public struct QuerySourceEntry: Sendable {
    public let name: String
    let parse: @Sendable ([String: QueryValue]) throws -> any QuerySource

    public init<Source: QuerySource>(_ type: Source.Type) {
        name = Source.name
        parse = { try Source(params: $0) }
    }
}

/// Reads a source's parameters and collects what is wrong with them.
public struct QueryParams {
    private let values: [String: QueryValue]
    private var read: Set<String> = []
    private var problems: [QueryProblems.Problem] = []

    public init(_ values: [String: QueryValue]) {
        self.values = values
    }

    public mutating func value(_ name: String) -> QueryValue? {
        read.insert(name)
        return values[name]
    }

    public mutating func fail(_ name: String, _ message: String) {
        problems.append(QueryProblems.Problem(param: name, message: message))
    }

    public mutating func integer(_ name: String, in range: ClosedRange<Int>, default fallback: Int) -> Int {
        guard let value = value(name) else { return fallback }
        guard case .number(let number) = value, number.rounded() == number, number >= Double(range.lowerBound),
              number <= Double(range.upperBound) else {
            fail(name, "must be a whole number from \(range.lowerBound) to \(range.upperBound)")
            return fallback
        }
        return Int(number)
    }

    public mutating func choice<Choice: RawRepresentable & CaseIterable>(_ name: String, default fallback: Choice) -> Choice
        where Choice.RawValue == String {
        guard let value = value(name) else { return fallback }
        guard case .text(let text) = value, let choice = Choice(rawValue: text) else {
            fail(name, "must be one of \(Choice.allCases.map(\.rawValue).joined(separator: ", "))")
            return fallback
        }
        return choice
    }

    public mutating func text(_ name: String, length: Int = 100) -> String? {
        guard let value = value(name) else { return nil }
        guard case .text(let text) = value, (1...length).contains(text.unicodeScalars.count) else {
            fail(name, "must be a text of 1 to \(length) characters")
            return nil
        }
        return text
    }

    /// A list of texts; `length` counts Unicode scalars (code points), as JSON Schema's maxLength does.
    public mutating func texts(_ name: String, count: ClosedRange<Int>, length: Int, noun: String = "names") -> [String]? {
        guard let value = value(name) else { return nil }
        guard case .list(let items) = value, count.contains(items.count) else {
            fail(name, "must be a list of \(count.lowerBound) to \(count.upperBound) \(noun)")
            return nil
        }
        let texts = items.compactMap { item -> String? in
            if case .text(let text) = item, !text.isEmpty, text.unicodeScalars.count <= length { text } else { nil }
        }
        guard texts.count == items.count else {
            fail(name, "must hold \(noun) of 1 to \(length) characters")
            return nil
        }
        return texts
    }

    /// Fails on parameters the source did not read.
    public mutating func finish() throws(QueryProblems) {
        for name in values.keys.sorted() where !read.contains(name) {
            fail(name, "unknown field; the format does not allow it")
        }
        if !problems.isEmpty { throw QueryProblems(problems: problems) }
    }
}

/// Title filters (`titleStartsWith`, `titleContains`, `titleExcludes`): plain text, compared folded. The same as
/// `fold` and `titleMatch` in integrations/executor-orbit/queries.ts; docs/fixtures/title-filters.json checks both.
public enum QueryText {
    /// Lowercased (Unicode default mapping), decomposed (NFD), without combining marks (\p{M}), final sigma ς read
    /// as σ, as Unicode scalars: "Früh", "FRUH" and "fruh" fold alike.
    public static func fold(_ text: String) -> [Unicode.Scalar] {
        text.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.compactMap { scalar in
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: nil
            default: scalar == "\u{03C2}" ? "\u{03C3}" : scalar
            }
        }
    }

    static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    /// Whether the title, without leading white space, starts with the entry followed by its end or a character
    /// that is no letter or digit: "Früh" matches "Früh 6:00" and "früh-dienst" but not "Frühstück".
    public static func startsWith(_ title: [Unicode.Scalar], _ entry: [Unicode.Scalar]) -> Bool {
        let start = title.firstIndex { !$0.properties.isWhitespace } ?? title.endIndex
        let rest = title[start...]
        guard rest.starts(with: entry) else { return false }
        let next = rest.index(rest.startIndex, offsetBy: entry.count)
        return next == rest.endIndex || !isLetterOrDigit(rest[next])
    }

    public static func contains(_ title: [Unicode.Scalar], _ entry: [Unicode.Scalar]) -> Bool {
        guard !entry.isEmpty else { return true }
        guard entry.count <= title.count else { return false }
        return (0...(title.count - entry.count)).contains { title[$0..<($0 + entry.count)].elementsEqual(entry) }
    }
}

/// Queries (format revision 2.5): a manifest's `queries` compute lists from on-device data. Values read as
/// `query.<name>.count` (rows, at most the limit), `query.<name>.total` (every match) and
/// `query.<name>.<n>.<field>` for n from 1 to the limit, or `item("<name>", n, "<field>")` in an expression.
public enum MiniAppQueries {
    public static let sources = [
        QuerySourceEntry(CalendarQuery.self), QuerySourceEntry(HealthQuery.self), QuerySourceEntry(WorkoutsQuery.self),
        QuerySourceEntry(SleepQuery.self), QuerySourceEntry(ReminderQuery.self), QuerySourceEntry(BirthdayQuery.self),
        QuerySourceEntry(ExecutorQuery.self),
    ]
    public static let maxQueries = 10
    public static let prefix = "query."
    /// The snapshot keeps every app's values apart: `query@<app id>.<name>.…`; `DataSnapshot.forApp` reads them back.
    static let storedPrefix = SystemDataKey.Source.queries.prefix

    /// What `:unit` shows a query field as, by its name: fields keep one meaning across sources.
    static let fieldDisplays = WorkoutsQuery.displays.merging(SleepQuery.displays) { first, _ in first }

    public static func display(of key: String) -> DataDisplay? {
        let parts = key.split(separator: ".")
        return parts.count == 4 && parts[0] == "query" ? fieldDisplays[String(parts[3])] : nil
    }

    public static func source(named name: String) -> QuerySourceEntry? {
        sources.first { $0.name == name }
    }

    public static func parse(_ query: MiniAppQuery) -> Result<any QuerySource, QueryProblems> {
        guard let name = query.source else {
            return .failure(QueryProblems(problems: [.init(param: "", message: "missing required field \"source\"")]))
        }
        guard let source = source(named: name) else {
            let names = sources.map(\.name).joined(separator: ", ")
            return .failure(QueryProblems(problems: [.init(param: "source", message: "must be one of \(names)")]))
        }
        do {
            return .success(try source.parse(query.params))
        } catch {
            return .failure(error as? QueryProblems ?? QueryProblems(problems: [.init(param: "", message: "\(error)")]))
        }
    }

    public static func storedKey(_ key: String, app: String) -> String {
        storedPrefix + app + "." + key.dropFirst(prefix.count)
    }

    /// The app whose query value a snapshot key holds.
    public static func app(ofStoredKey key: String) -> String? {
        guard key.hasPrefix(storedPrefix) else { return nil }
        return key.dropFirst(storedPrefix.count).split(separator: ".", maxSplits: 1).first.map(String.init)
    }

    /// The kind of a `query.…` key, or what is wrong with it.
    public static func kind(of key: String, in queries: [String: Result<any QuerySource, QueryProblems>]) -> Result<DataKey.Kind?, KeyProblem> {
        let parts = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3, parts[0] == "query" else { return .failure(KeyProblem(message: shape(key))) }
        guard let parsed = queries[parts[1]] else {
            return .failure(KeyProblem(message: "query \"\(parts[1])\" is not declared in queries"))
        }
        if parts.count == 3, parts[2] == "count" || parts[2] == "total" { return .success(.number) }
        if parts.count == 3, Int(parts[2]) == nil {
            guard case .success(let query) = parsed else { return .success(nil) }
            switch query.valueKind(parts[2]) {
            case .success(let kind)?: return .success(kind)
            case .failure(let problem)?: return .failure(KeyProblem(message: "\"\(key)\": \(problem.message)"))
            case nil: return .failure(KeyProblem(message: shape(key)))
            }
        }
        guard parts.count == 4, let slot = Int(parts[2]), String(slot) == parts[2] else { return .failure(KeyProblem(message: shape(key))) }
        guard case .success(let query) = parsed else { return .success(nil) }
        guard (1...query.limit).contains(slot) else {
            return .failure(KeyProblem(message: "\"\(key)\": query \"\(parts[1])\" has slots 1 to \(query.limit) (its limit)"))
        }
        return query.fieldKind(parts[3]).mapError { KeyProblem(message: "\"\(key)\": \($0.message)") }
    }

    public struct KeyProblem: Error, Sendable {
        public var message: String
    }

    private static func shape(_ key: String) -> String {
        "unknown data key \"\(key)\"; a query reads as query.<name>.count, query.<name>.total or query.<name>.<n>.<field>"
    }

    /// Every app's query values, under stored keys; calendar queries read only the app's `calendars`.
    public static func points(for apps: [MiniAppManifest], inputs: QueryInputs, at date: Date, calendar: Calendar,
                              earlier: [String: DataPoint] = [:], keeping: Set<Permission> = [.health],
                              calendars: (String) -> CalendarSelection? = { _ in nil }) -> [String: DataPoint] {
        apps.reduce(into: [:]) { points, app in
            var inputs = inputs
            if let events = inputs.events, let selection = calendars(app.id) { inputs.events = selection.events(events) }
            points.merge(Self.points(for: app, inputs: inputs, at: date, calendar: calendar, earlier: earlier, keeping: keeping)) { _, new in new }
        }
    }

    /// `earlier` holds query values computed before: a query of a `keeping` permission without its input keeps them,
    /// such as Health while the phone is locked.
    public static func points(for app: MiniAppManifest, inputs: QueryInputs, at date: Date, calendar: Calendar,
                              earlier: [String: DataPoint] = [:], keeping: Set<Permission> = [.health]) -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        for (name, query) in app.parsedQueries {
            guard let result = query.rows(inputs, at: date, calendar: calendar) else {
                if let permission = type(of: query).permission, keeping.contains(permission) {
                    let own = storedPrefix + app.id + "." + name + "."
                    points.merge(earlier.filter { $0.key.hasPrefix(own) }) { _, kept in kept }
                }
                continue
            }
            let expiry = result.changes.filter { $0 > date }.min()
            var values: [String: DataValue] = [
                "\(name).count": .number(Double(result.rows.count)),
                "\(name).total": .number(Double(result.total)),
            ]
            for (field, value) in result.summary { values["\(name).\(field)"] = value }
            for (index, row) in result.rows.prefix(query.limit).enumerated() {
                for (field, value) in row { values["\(name).\(index + 1).\(field)"] = value }
            }
            for (key, value) in values {
                points[storedPrefix + app.id + "." + key] = DataPoint(value, updatedAt: date, expiresAt: expiry)
            }
        }
        return points
    }
}

extension MiniAppManifest {
    /// The queries whose parameters are valid, by name.
    public var parsedQueries: [String: any QuerySource] {
        (queries ?? [:]).compactMapValues { try? MiniAppQueries.parse($0).get() }
    }

    public var queryPermissions: Set<Permission> {
        Set(parsedQueries.values.compactMap { type(of: $0).permission })
    }

    func parsedQueries<Source: QuerySource>(_ type: Source.Type) -> [Source] {
        parsedQueries.values.compactMap { $0 as? Source }
    }
}

extension DataSnapshot {
    /// The snapshot as one app reads it: its own query values as `query.<name>.…`, no other app's, and calendar
    /// values from its calendars.
    public func forApp(_ id: String) -> DataSnapshot {
        let stored = MiniAppQueries.storedPrefix, own = stored + id + "."
        var scoped = withOwnCalendars(of: id).points.filter { !$0.key.hasPrefix(stored) }
        for (key, point) in points where key.hasPrefix(own) {
            scoped[MiniAppQueries.prefix + key.dropFirst(own.count)] = point
        }
        return DataSnapshot(points: scoped)
    }

    /// The snapshot without other apps' query values, still under stored keys, and with the app's calendar values.
    public func keepingQueries(of id: String) -> DataSnapshot {
        let stored = MiniAppQueries.storedPrefix, own = stored + id + "."
        return DataSnapshot(points: withOwnCalendars(of: id).points.filter { !$0.key.hasPrefix(stored) || $0.key.hasPrefix(own) })
    }
}
