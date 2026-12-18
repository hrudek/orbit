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

    public init(rows: [[String: DataValue]], total: Int, changes: [Date]) {
        self.rows = rows
        self.total = total
        self.changes = changes
    }
}

/// The data a query source reads; nil while it cannot be read (no permission, not loaded).
public struct QueryInputs: Sendable {
    public var events: [CalendarEvent]?

    public init(events: [CalendarEvent]? = nil) {
        self.events = events
    }
}

/// A kind of query: one `source` value. A source reads its parameters, names its fields and computes rows from
/// the inputs. Register it in `MiniAppQueries.sources`.
public protocol QuerySource: Sendable {
    static var name: String { get }
    static var fields: [String: DataKey.Kind] { get }
    /// The access the source reads, which Orbit asks for when it installs an app with such a query.
    static var permission: Permission? { get }
    /// Throws `QueryProblems`.
    init(params: [String: QueryValue]) throws
    /// The most rows the query exposes: slots 1 to `limit`.
    var limit: Int { get }
    func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows?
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

    private mutating func value(_ name: String) -> QueryValue? {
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

    public mutating func texts(_ name: String, count: ClosedRange<Int>, length: Int) -> [String]? {
        guard let value = value(name) else { return nil }
        guard case .list(let items) = value, count.contains(items.count) else {
            fail(name, "must be a list of \(count.lowerBound) to \(count.upperBound) names")
            return nil
        }
        let texts = items.compactMap { item -> String? in
            if case .text(let text) = item, !text.isEmpty, text.count <= length { text } else { nil }
        }
        guard texts.count == items.count else {
            fail(name, "must hold names of 1 to \(length) characters")
            return nil
        }
        return texts
    }

    public static let patternLength = 200

    /// A case-insensitive regular expression, read by ICU on the phone.
    public mutating func pattern(_ name: String) -> QueryPattern? {
        guard let value = value(name) else { return nil }
        guard case .text(let text) = value, (1...Self.patternLength).contains(text.count) else {
            fail(name, "must be a regular expression of 1 to \(Self.patternLength) characters")
            return nil
        }
        if let problem = QueryPattern.unsupported(text) {
            fail(name, problem)
            return nil
        }
        guard let pattern = QueryPattern(text) else {
            fail(name, "is not a valid regular expression")
            return nil
        }
        return pattern
    }

    /// Fails on parameters the source did not read.
    public mutating func finish() throws(QueryProblems) {
        for name in values.keys.sorted() where !read.contains(name) {
            fail(name, "unknown field; the format does not allow it")
        }
        if !problems.isEmpty { throw QueryProblems(problems: problems) }
    }
}

public struct QueryPattern: @unchecked Sendable {
    public let source: String
    private let regex: NSRegularExpression

    public init?(_ source: String) {
        guard let regex = try? NSRegularExpression(pattern: source, options: [.caseInsensitive]) else { return nil }
        self.source = source
        self.regex = regex
    }

    /// Patterns see at most this many characters of a text.
    public static let textLength = 200

    public func matches(_ text: String) -> Bool {
        let text = String(text.prefix(Self.textLength))
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The first capture group of the first match; nil when nothing matches, the pattern has no group or the group
    /// did not take part.
    public func firstGroup(in text: String) -> String? {
        let text = String(text.prefix(Self.textLength))
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), match.numberOfRanges > 1,
              let group = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[group])
    }

    private static let classEscapes = "dDwWsS"
    private static let plainEscapes = "nt"
    /// Characters with a meaning of their own: outside a class they need a backslash to stand for themselves.
    private static let syntax = "^$\\.*+?()[]{}|/"

    /// Whether a pattern stays inside the subset that ICU and JavaScript (the Executor validator and preview) read
    /// alike, and that runs fast on a 200-character title; nil when it does, else what is outside it. The same check
    /// as `unsupported` in integrations/executor-orbit/queries.ts: keep the two identical.
    ///
    /// The subset: characters; \d \D \w \W \s \S \b \B \n \t and a backslash before one of ^ $ \ . * + ? ( ) [ ] { } | /;
    /// `.`, `^`, `$`; classes [...] and [^...] of characters, ranges such as a-z and those escapes (no \b, and - also
    /// escapes); groups (...), (?:...), (?=...) and (?!...); `|`; quantifiers ? * + {n} {n,} {n,m} (n, m ≤ 100), each
    /// optionally lazy (?). A group repeated more than once holds no quantifier and no `|`, and the ranges of all
    /// quantifiers multiplied are at most 1000, counting * + {n,} as 200, ? as 2 and {n,m} as m - n + 1: ICU backtracks
    /// through every way to split a title among them, and measured on 200-character titles that stays under 50 ms.
    public static func unsupported(_ pattern: String) -> String? {
        let chars = Array(pattern.unicodeScalars)
        if chars.count > 200 { return "must be at most 200 characters" }
        func at(_ index: Int) -> Character? { index < chars.count ? Character(chars[index]) : nil }
        func isDigit(_ char: Character?) -> Bool { char.map { ("0"..."9").contains($0) } ?? false }
        func among(_ char: Character, _ set: String) -> Bool { set.contains(char) }
        /// An open group: whether it is a lookahead and holds a quantifier or `|`; the outermost entry is the pattern.
        struct Group { var lookahead = false, complex = false, empty = true }
        enum Last { case none, atom, lookahead, group }
        var groups = [Group()]
        /// The ranges of the quantifiers so far multiplied: a bound on how far ICU backtracks on one title.
        var cost = 1
        /// What the last item was: none at a start, a `|` or an anchor; else something a quantifier may follow.
        var last = Last.none
        var lastComplex = false
        var index = 0
        while index < chars.count {
            let char = Character(chars[index])
            let top = groups.count - 1
            switch char {
            case "\\":
                guard let next = at(index + 1) else { return "ends in a lone \\" }
                if next == "b" || next == "B" {
                    last = .none
                } else if among(next, classEscapes) || among(next, plainEscapes) || among(next, syntax) {
                    last = .atom
                } else {
                    return "uses \\\(next); the supported escapes are \\d \\D \\w \\W \\s \\S \\b \\B \\n \\t and \\ before ^ $ \\ . * + ? ( ) [ ] { } | /"
                }
                groups[top].empty = false
                lastComplex = false
                index += 2
            case "[":
                switch classEnd(chars, index) {
                case .failure(let problem): return problem.message
                case .success(let end): index = end
                }
                groups[top].empty = false
                last = .atom
                lastComplex = false
            case "(":
                var lookahead = false
                var length = 1
                if at(index + 1) == "?" {
                    let mark = at(index + 2)
                    if mark == ":" {
                        length = 3
                    } else if mark == "=" || mark == "!" {
                        (lookahead, length) = (true, 3)
                    } else {
                        return "uses (?" + (mark.map(String.init) ?? "") + "; the supported groups are (...), (?:...), (?=...) and (?!...)"
                    }
                }
                groups.append(Group(lookahead: lookahead))
                last = .none
                index += length
            case ")":
                if groups.count == 1 { return "has a ) without its (" }
                let group = groups.removeLast()
                if group.empty { return "has an empty group ()" }
                groups[top - 1].empty = false
                groups[top - 1].complex = groups[top - 1].complex || group.complex
                last = group.lookahead ? .lookahead : .group
                lastComplex = group.complex
                index += 1
            case "|":
                groups[top].complex = true
                last = .none
                index += 1
            case "^", "$":
                groups[top].empty = false
                last = .none
                index += 1
            case "*", "+", "?", "{":
                var length = 1
                var repeats = char != "?"
                var range = char == "?" ? 2 : 200
                if char == "{" {
                    var end = index + 1
                    func number() -> Int? {
                        let begin = end
                        while isDigit(at(end)) { end += 1 }
                        guard end > begin, end - begin <= 3 else { return nil }
                        return Int(String(String.UnicodeScalarView(chars[begin..<end])))
                    }
                    let low = number()
                    var high = low
                    if at(end) == "," {
                        end += 1
                        high = isDigit(at(end)) ? number() : nil
                    }
                    guard let low, at(end) == "}" else {
                        return "has a { that is not a quantifier {n}, {n,} or {n,m}; write \\{ for the character"
                    }
                    if low > 100 || high.map({ $0 > 100 || $0 < low }) == true { return "has a quantifier {n,m} outside 0 ≤ n ≤ m ≤ 100" }
                    repeats = high.map { $0 > 1 } ?? true
                    range = high.map { $0 - low + 1 } ?? 200
                    length = end - index + 1
                }
                if last == .none || last == .lookahead { return "has a quantifier that does not follow a character, class or group" }
                if at(index + length) == "?" { length += 1 }
                if at(index + length) == "+" { return "uses a possessive quantifier such as a++, which the format does not support" }
                if last == .group, repeats, lastComplex {
                    return "repeats a group that holds a quantifier or |, such as (a+)+ or (a|b)+, which can take seconds on a long title; write (a|b) as a class [ab]"
                }
                groups[top].complex = true
                cost *= range
                if cost > 1000 { return "has quantifiers that together can take seconds on a long title: their ranges multiplied may be at most 1000, where *, + and {n,} count 200, ? 2 and {n,m} m-n+1; write {1,20} instead of a second +" }
                last = .none
                index += length
            case "]", "}":
                return "has a lone \(char); write \\\(char) for the character"
            default:
                groups[top].empty = false
                last = .atom
                lastComplex = false
                index += 1
            }
        }
        if groups.count > 1 { return "has a ( without its )" }
        return nil
    }

    private struct Problem: Error { let message: String }

    /// The index after a class that starts at `start`, or what is outside the subset in it.
    private static func classEnd(_ chars: [Unicode.Scalar], _ start: Int) -> Result<Int, Problem> {
        let message = Problem(message: "has a class [...] with something other than characters, ranges such as a-z and the escapes \\d \\D \\w \\W \\s \\S \\n \\t and \\ before punctuation")
        func at(_ index: Int) -> Character? { index < chars.count ? Character(chars[index]) : nil }
        var index = start + 1
        if at(index) == "^" { index += 1 }
        let first = index
        var dashes = 0
        if at(index) == "]" { return .failure(Problem(message: "has an empty class [] or [^]")) }
        if at(index) == ":" { return .failure(message) }
        /// One member at `index`: a single character (with its code point and whether a range may not end in it) or a class escape.
        func member() -> (length: Int, point: UInt32?, dash: Bool)? {
            guard let char = at(index), char != "[", char != "]" else { return nil }
            if char == "&", at(index + 1) == "&" { return nil }
            if char == "-" {
                if index != first, at(index + 1) != "]", at(index + 1) != nil { return nil }
                dashes += 1
                if dashes > 1 { return nil }
            }
            if char != "\\" { return (1, chars[index].value, char == "-" || char == "&") }
            guard let next = at(index + 1) else { return nil }
            if classEscapes.contains(next) { return (2, nil, false) }
            if next == "n" { return (2, 10, false) }
            if next == "t" { return (2, 9, false) }
            if syntax.contains(next) || next == "-" { return (2, chars[index + 1].value, next == "-") }
            return nil
        }
        while at(index) != "]" {
            if at(index) == nil { return .failure(Problem(message: "has a [ without its ]")) }
            guard let low = member() else { return .failure(message) }
            index += low.length
            if at(index) == "-", let after = at(index + 1), after != "]" {
                index += 1
                guard let high = member(), let lowPoint = low.point, let highPoint = high.point, !low.dash, !high.dash else {
                    return .failure(message)
                }
                if highPoint < lowPoint { return .failure(Problem(message: "has a range such as z-a that runs backwards")) }
                index += high.length
            }
        }
        return .success(index + 1)
    }
}

/// Queries (format revision 2.5): a manifest's `queries` compute lists from on-device data. Values read as
/// `query.<name>.count` (rows, at most the limit), `query.<name>.total` (every match) and
/// `query.<name>.<n>.<field>` for n from 1 to the limit, or `item("<name>", n, "<field>")` in an expression.
public enum MiniAppQueries {
    public static let sources = [QuerySourceEntry(CalendarQuery.self)]
    public static let maxQueries = 10
    public static let prefix = "query."
    /// The snapshot keeps every app's values apart: `query@<app id>.<name>.…`; `DataSnapshot.forApp` reads them back.
    static let storedPrefix = SystemDataKey.Source.queries.prefix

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
        guard parts.count == 4, let slot = Int(parts[2]), String(slot) == parts[2] else { return .failure(KeyProblem(message: shape(key))) }
        guard case .success(let query) = parsed else { return .success(nil) }
        guard (1...query.limit).contains(slot) else {
            return .failure(KeyProblem(message: "\"\(key)\": query \"\(parts[1])\" has slots 1 to \(query.limit) (its limit)"))
        }
        let source = type(of: query)
        guard let kind = source.fields[parts[3]] else {
            let fields = source.fields.keys.sorted().joined(separator: ", ")
            return .failure(KeyProblem(message: "\"\(key)\": \(source.name) queries have no field \"\(parts[3])\"; use one of \(fields)"))
        }
        return .success(kind)
    }

    public struct KeyProblem: Error, Sendable {
        public var message: String
    }

    private static func shape(_ key: String) -> String {
        "unknown data key \"\(key)\"; a query reads as query.<name>.count, query.<name>.total or query.<name>.<n>.<field>"
    }

    /// Every app's query values, under stored keys.
    public static func points(for apps: [MiniAppManifest], inputs: QueryInputs, at date: Date, calendar: Calendar) -> [String: DataPoint] {
        apps.reduce(into: [:]) { points, app in points.merge(Self.points(for: app, inputs: inputs, at: date, calendar: calendar)) { _, new in new } }
    }

    public static func points(for app: MiniAppManifest, inputs: QueryInputs, at date: Date, calendar: Calendar) -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        for (name, query) in app.parsedQueries {
            guard let result = query.rows(inputs, at: date, calendar: calendar) else { continue }
            let expiry = result.changes.filter { $0 > date }.min()
            var values: [String: DataValue] = [
                "\(name).count": .number(Double(result.rows.count)),
                "\(name).total": .number(Double(result.total)),
            ]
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
    /// The snapshot as one app reads it: its own query values as `query.<name>.…`, no other app's.
    public func forApp(_ id: String) -> DataSnapshot {
        let stored = MiniAppQueries.storedPrefix, own = stored + id + "."
        var scoped = points.filter { !$0.key.hasPrefix(stored) }
        for (key, point) in points where key.hasPrefix(own) {
            scoped[MiniAppQueries.prefix + key.dropFirst(own.count)] = point
        }
        return DataSnapshot(points: scoped)
    }

    /// The snapshot without other apps' query values, still under stored keys.
    public func keepingQueries(of id: String) -> DataSnapshot {
        let stored = MiniAppQueries.storedPrefix, own = stored + id + "."
        return DataSnapshot(points: points.filter { !$0.key.hasPrefix(stored) || $0.key.hasPrefix(own) })
    }
}
