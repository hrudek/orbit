import Foundation

/// `"source": "executor"`: the result of an Executor tool, which the app fetches every `refreshMinutes` and keeps for
/// the widgets. `rows` picks a list in the result, each entry a row; without it a list result is the rows and any
/// other result is one row whose fields also read as `query.<name>.<field>`. `fields` maps field names to paths in a
/// row; without it a row's fields are its own top-level numbers, texts and flags named like a query. Values read as
/// numbers (flags 1 or 0), dates (ISO 8601 texts with a time and an offset) or texts; `updated` is when the result
/// was fetched and `error` why the last fetch failed.
public struct ExecutorQuery: QuerySource {
    public static let name = "executor"
    public static let permission: Permission? = nil
    public static let fields: [String: DataKey.Kind] = [:]
    /// Values every executor query has besides the rows.
    public static let ownValues: [String: DataKey.Kind] = ["updated": .date, "error": .text]
    static let reserved: Set<String> = ["count", "total", "updated", "error"]
    public static let maxRows = 20
    public static let maxFields = 20
    public static let textLength = 200
    /// The most bytes a result keeps, about: rows past it are left out.
    public static let maxBytes = 16_384
    static let maxInputBytes = 4_096

    public var path: String
    public var input: QueryValue
    public var refreshMinutes: Int
    public var rowsPath: [String]?
    public var fieldPaths: [String: [String]]?
    public var limit: Int

    public init(params: [String: QueryValue]) throws {
        var reader = QueryParams(params)
        path = Self.toolPath(&reader) ?? ""
        input = Self.input(&reader)
        refreshMinutes = reader.integer("refreshMinutes", in: 15...1440, default: 30)
        rowsPath = Self.dotPath(&reader, "rows")
        fieldPaths = Self.fieldPaths(&reader)
        limit = reader.integer("limit", in: 1...Self.maxRows, default: 10)
        try reader.finish()
    }

    /// Queries with the same key share one fetch and one stored result.
    public var cacheKey: String {
        var key: [String: QueryValue] = ["path": .text(path), "input": input]
        if let rowsPath { key["rows"] = .text(rowsPath.joined(separator: ".")) }
        if let fieldPaths { key["fields"] = .object(fieldPaths.mapValues { .text($0.joined(separator: ".")) }) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(key)).map { String(decoding: $0, as: UTF8.self) } ?? path
    }

    public func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows? {
        guard let result = inputs.executor?[cacheKey] else { return nil }
        var values = result.values
        if let updated = result.updated { values["updated"] = .date(updated) }
        if let error = result.error { values["error"] = .text(error) }
        return QueryRows(rows: Array(result.rows.prefix(limit)), total: result.total, changes: [], summary: values)
    }

    public func fieldKind(_ field: String) -> Result<DataKey.Kind?, MiniAppQueries.KeyProblem> {
        if let fieldPaths {
            guard fieldPaths[field] != nil else {
                return .failure(.init(message: "this query's fields are \(fieldPaths.keys.sorted().joined(separator: ", "))"))
            }
        } else if !Self.isFieldName(field) {
            return .failure(.init(message: "\"\(field)\" is not a field name: letters and digits, starting with a small letter"))
        }
        return .success(nil)
    }

    public func valueKind(_ value: String) -> Result<DataKey.Kind?, MiniAppQueries.KeyProblem>? {
        if let kind = Self.ownValues[value] { return .success(kind) }
        guard rowsPath == nil else {
            return .failure(.init(message: "a query with rows has only count, total, updated and error besides its rows"))
        }
        return fieldKind(value)
    }

    /// The rows and values of a tool's result.
    public func extract(_ value: QueryValue, at date: Date) -> ExecutorQueryResult {
        var target: QueryValue? = value
        if let rowsPath {
            target = Self.resolve(rowsPath, in: value)
            guard case .list = target else {
                return ExecutorQueryResult(updated: date, error: "the result has no list at \"\(rowsPath.joined(separator: "."))\"")
            }
        }
        switch target {
        case .list(let items):
            var rows = items.prefix(Self.maxRows).map(row)
            var bytes = rows.map(Self.bytes).reduce(0, +)
            while bytes > Self.maxBytes, let last = rows.popLast() { bytes -= Self.bytes(last) }
            return ExecutorQueryResult(rows: rows, total: items.count, updated: date)
        case .null?, nil:
            return ExecutorQueryResult(updated: date)
        case let target?:
            let row = row(target)
            guard Self.bytes(row) <= Self.maxBytes else { return ExecutorQueryResult(updated: date, error: "the result is too large") }
            return ExecutorQueryResult(rows: [row], total: 1, values: row.filter { !Self.reserved.contains($0.key) }, updated: date)
        }
    }

    private func row(_ item: QueryValue) -> [String: DataValue] {
        if let fieldPaths {
            return fieldPaths.compactMapValues { Self.resolve($0, in: item).flatMap(Self.dataValue) }
        }
        guard case .object(let object) = item else { return Self.dataValue(item).map { ["value": $0] } ?? [:] }
        var row: [String: DataValue] = [:]
        for (key, value) in object.sorted(by: { $0.key < $1.key }) where Self.isFieldName(key) && row.count < Self.maxFields {
            if let value = Self.dataValue(value) { row[key] = value }
        }
        return row
    }

    static func dataValue(_ value: QueryValue) -> DataValue? {
        switch value {
        case .number(let number): number.isFinite ? .number(number) : nil
        case .bool(let flag): .number(flag ? 1 : 0)
        case .text(let text): date(text).map(DataValue.date) ?? .text(String(text.prefix(textLength)))
        case .null, .list, .object: nil
        }
    }

    /// An ISO 8601 date-time as `isDateTime` reads it, such as 2026-12-18T09:30:00Z.
    static func date(_ text: String) -> Date? {
        guard isDateTime(text) else { return nil }
        return (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }

    /// YYYY-MM-DDTHH:MM:SS, an optional fraction, then Z or ±HH:MM: the same as inferKind in
    /// integrations/executor-orbit/queries.ts; docs/fixtures/executor-dates.json checks both.
    static func isDateTime(_ text: String) -> Bool {
        let units = Array(text.utf8)
        func digits(_ range: Range<Int>) -> Bool { range.allSatisfy { $0 < units.count && (48...57).contains(units[$0]) } }
        func at(_ index: Int, _ character: Character) -> Bool { index < units.count && units[index] == character.asciiValue! }
        guard digits(0..<4), at(4, "-"), digits(5..<7), at(7, "-"), digits(8..<10), at(10, "T"), digits(11..<13), at(13, ":"),
              digits(14..<16), at(16, ":"), digits(17..<19) else { return false }
        var index = 19
        if at(index, ".") {
            index += 1
            let start = index
            while digits(index..<index + 1) { index += 1 }
            guard index > start else { return false }
        }
        if at(index, "Z") { return index + 1 == units.count }
        return units.count == index + 6 && (at(index, "+") || at(index, "-")) && digits(index + 1..<index + 3) && at(index + 3, ":")
            && digits(index + 4..<index + 6)
    }

    static func bytes(_ row: [String: DataValue]) -> Int {
        row.reduce(0) { total, field in
            if case .text(let text) = field.value { return total + field.key.utf8.count + text.utf8.count + 8 }
            return total + field.key.utf8.count + 16
        }
    }

    static func resolve(_ path: [String], in value: QueryValue) -> QueryValue? {
        path.reduce(value as QueryValue?) { current, segment in
            switch current {
            case .object(let object)?: object[segment]
            case .list(let items)?: Int(segment).flatMap { items.indices.contains($0) ? items[$0] : nil }
            default: nil
            }
        }
    }

    /// A name like a query's: ^[a-z][A-Za-z0-9]{0,31}$.
    static func isFieldName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, name.count <= 32, ("a"..."z").contains(first) else { return false }
        return name.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
    }

    private static func toolPath(_ reader: inout QueryParams) -> String? {
        guard let value = reader.value("path") else {
            reader.fail("path", "is required: an Executor tool path such as tools.<app>.<tool>")
            return nil
        }
        guard case .text(let path) = value, (8...300).contains(path.count), path.hasPrefix("tools.") || path.hasPrefix("tools["),
              !path.contains(where: \.isWhitespace) else {
            reader.fail("path", "must be an Executor tool path such as tools.<app>.<tool>")
            return nil
        }
        if path.hasPrefix("tools.executor.") || path.hasPrefix("tools[\"executor\"]") {
            reader.fail("path", "cannot call Executor's own tools (tools.executor.*)")
            return nil
        }
        return path
    }

    private static func input(_ reader: inout QueryParams) -> QueryValue {
        guard let value = reader.value("input") else { return .object([:]) }
        guard case .object = value else {
            reader.fail("input", "must be an object: the tool's input")
            return .object([:])
        }
        if let data = try? JSONEncoder().encode(value), data.count > maxInputBytes {
            reader.fail("input", "must be at most \(maxInputBytes) bytes as JSON")
        }
        return value
    }

    private static func dotPath(_ reader: inout QueryParams, _ name: String) -> [String]? {
        guard let value = reader.value(name) else { return nil }
        guard case .text(let text) = value, let path = parsePath(text) else {
            reader.fail(name, "must be a dot path such as messages or data.items: up to 8 names or indexes")
            return nil
        }
        return path
    }

    static func parsePath(_ text: String) -> [String]? {
        let segments = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard (1...100).contains(text.count), segments.count <= 8, segments.allSatisfy({ segment in
            !segment.isEmpty && segment.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-") }
        }) else { return nil }
        return segments
    }

    private static func fieldPaths(_ reader: inout QueryParams) -> [String: [String]]? {
        guard let value = reader.value("fields") else { return nil }
        guard case .object(let fields) = value, (1...maxFields).contains(fields.count) else {
            reader.fail("fields", "must map 1 to \(maxFields) field names to dot paths in a row")
            return nil
        }
        var paths: [String: [String]] = [:]
        for (field, path) in fields.sorted(by: { $0.key < $1.key }) {
            if !isFieldName(field) || reserved.contains(field) {
                reader.fail("fields", "\"\(field)\" is not a field name: letters and digits, starting with a small letter; not count, total, updated or error")
            } else if case .text(let text) = path, let parsed = parsePath(text) {
                paths[field] = parsed
            } else {
                reader.fail("fields", "\"\(field)\" must map to a dot path such as subject or from.name")
            }
        }
        return paths
    }
}

/// What the app last fetched for one executor query.
public struct ExecutorQueryResult: Codable, Hashable, Sendable {
    public var rows: [[String: DataValue]]
    public var total: Int
    public var values: [String: DataValue]
    /// When the rows were fetched; they stay when a later fetch fails.
    public var updated: Date?
    /// When the app last asked Executor.
    public var attempted: Date
    public var error: String?

    public init(rows: [[String: DataValue]] = [], total: Int = 0, values: [String: DataValue] = [:], updated: Date?,
                attempted: Date? = nil, error: String? = nil) {
        self.rows = rows
        self.total = total
        self.values = values
        self.updated = updated
        self.attempted = attempted ?? updated ?? .distantPast
        self.error = error
    }

    /// This result after a failed fetch: the rows stay unless `clear`.
    public func failed(_ error: String, at date: Date, clear: Bool = false) -> ExecutorQueryResult {
        clear ? ExecutorQueryResult(updated: nil, attempted: date, error: error)
            : ExecutorQueryResult(rows: rows, total: total, values: values, updated: updated, attempted: date, error: error)
    }
}

/// The executor query results in the App Group, which the widgets read.
public struct ExecutorQueryStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var shared: ExecutorQueryStore {
        ExecutorQueryStore(url: OrbitShared.containerURL.appending(path: "executor-queries.json", directoryHint: .notDirectory))
    }

    public func load() -> [String: ExecutorQueryResult] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: ExecutorQueryResult].self, from: data)) ?? [:]
    }

    public func save(_ results: [String: ExecutorQueryResult]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(results).write(to: url, options: .atomic)
    }
}
