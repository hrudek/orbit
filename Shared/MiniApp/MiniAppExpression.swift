import Foundation
import Synchronization

/// A value an expression computes (format revision 2.4).
public enum MiniAppValue: Hashable, Sendable {
    case number(Double)
    case text(String)
    case bool(Bool)
    case date(Date)

    public var isTruthy: Bool {
        switch self {
        case .number(let value): value != 0
        case .text(let value): !value.isEmpty
        case .bool(let value): value
        case .date: true
        }
    }
}

/// An Orbit expression: `=` followed by a formula over data keys, `index`, `now` and functions. The Executor app's
/// integrations/executor-orbit/expression.ts implements the same language; docs/fixtures/expressions.json keeps
/// the two in step. Parsed once per source text and cached; one that does not parse keeps its error and has no value.
public struct MiniAppExpression: Codable, Hashable, Sendable {
    public static let maxLength = 500
    public static let maxDepth = 32
    static let magnitude = 1e15
    public static let styles = ["long", "short", "narrow"]

    public let source: String
    let root: Node?
    public let error: Error?

    // By UTF-8 bytes: String's == treats canonically equivalent text as equal, the language compares UTF-16 units.
    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.source.utf8.elementsEqual(rhs.source.utf8) }
    public func hash(into hasher: inout Hasher) { for byte in source.utf8 { hasher.combine(byte) } }

    public struct Error: Swift.Error, Hashable, Sendable {
        public var message: String
        public var at: Int
    }

    public enum ValueType: String, Sendable {
        case number, text, bool, date, any
    }

    /// How often the value can change with the clock alone.
    public enum Clock: Int, Comparable, Sendable {
        case none, day, hour, minute
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    indirect enum Node: Sendable {
        case literal(MiniAppValue)
        case name(String)
        case negate(Node)
        case not(Node)
        case binary(String, Node, Node)
        case conditional(Node, Node, Node)
        case call(String, [Node])

        var height: Int {
            switch self {
            case .literal, .name: 1
            case .negate(let operand), .not(let operand): 1 + operand.height
            case .binary(_, let left, let right): 1 + max(left.height, right.height)
            case .conditional(let test, let then, let otherwise): 1 + max(test.height, then.height, otherwise.height)
            case .call(_, let args): 1 + (args.map(\.height).max() ?? 0)
            }
        }
    }

    struct Signature {
        var args: [ValueType]
        var optional = 0
        var variadic = false
        var returns: ValueType
    }

    static let dateParts = ["day", "month", "year", "weekday", "week", "weekYear", "dayOfYear", "daysInYear", "daysInMonth", "hour", "minute"]
    static let functions: [String: Signature] = {
        var table: [String: Signature] = [
            "min": Signature(args: [.number], variadic: true, returns: .number),
            "max": Signature(args: [.number], variadic: true, returns: .number),
            "abs": Signature(args: [.number], returns: .number),
            "floor": Signature(args: [.number], returns: .number),
            "ceil": Signature(args: [.number], returns: .number),
            "round": Signature(args: [.number, .number], optional: 1, returns: .number),
            "clamp": Signature(args: [.number, .number, .number], returns: .number),
            "today": Signature(args: [], returns: .date),
            "date": Signature(args: [.number, .number, .number], returns: .date),
            "nextDate": Signature(args: [.number, .number], returns: .date),
            "daysUntil": Signature(args: [.date], returns: .number),
            "daysBetween": Signature(args: [.date, .date], returns: .number),
            "addDays": Signature(args: [.date, .number], returns: .date),
            "calendarURL": Signature(args: [.date], returns: .text),
            "reminderURL": Signature(args: [.text], returns: .text),
            "weekdayName": Signature(args: [.number, .text], optional: 1, returns: .text),
            "monthName": Signature(args: [.number, .text], optional: 1, returns: .text),
            "format": Signature(args: [.any, .text], returns: .text),
            "text": Signature(args: [.any], returns: .text),
            "pad": Signature(args: [.number, .number], returns: .text),
            "has": Signature(args: [.text], returns: .bool),
            "item": Signature(args: [.text, .number, .text], returns: .any),
        ]
        for name in dateParts { table[name] = Signature(args: [.date], optional: 1, returns: .number) }
        return table
    }()

    private static let cache = Mutex<[[UInt8]: Result<Node, Error>]>([:])

    /// Parses the expression after a leading "=".
    public init(_ source: String) throws(Error) {
        self.init(parsing: source)
        if let error { throw error }
    }

    public init(parsing source: String) {
        self.source = source
        let key = Array(source.utf8)
        let found = Self.cache.withLock { $0[key] } ?? {
            let result = Result<Node, Error> { () throws(Error) -> Node in
                let units = Array(source.utf16)
                let body = units.first == 61 ? 1 : 0
                if units.count - body > Self.maxLength { throw Error(message: "longer than \(Self.maxLength) characters", at: body) }
                var parser = try Parser(units, start: body)
                let node = try parser.expression()
                if parser.token.kind != .end { throw Error(message: "unexpected \"\(parser.token.text)\"", at: parser.token.at) }
                return try Self.finish(node, length: units.count - body, at: body)
            }
            Self.cache.withLock { cache in
                if cache.count > 1000 { cache.removeAll() }
                cache[key] = result
            }
            return result
        }()
        switch found {
        case .success(let node):
            root = node
            error = nil
        case .failure(let failure):
            root = nil
            error = failure
        }
    }

    init(source: String, root: Node) {
        self.source = source
        self.root = root
        error = nil
    }

    public init(from decoder: any Decoder) throws {
        self.init(parsing: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(source)
    }

    static func finish(_ node: Node, length: Int, at: Int) throws(Error) -> Node {
        if length > maxLength { throw Error(message: "longer than \(maxLength) characters", at: at) }
        if node.height > maxDepth { throw Error(message: "nests deeper than \(maxDepth) levels", at: at) }
        return node
    }

    public func evaluate(in context: DataContext) -> MiniAppValue? {
        root.flatMap { Self.evaluate($0, in: context) }
    }

    /// The value as text in the format; with `unit`, a data key's own value reads like `{key:unit}`, with the key's unit.
    public func text(in context: DataContext, as format: MiniAppValueFormat?) -> String? {
        root.flatMap { Self.text(of: $0, in: context, as: format) }
    }

    /// Every data key or state value the expression reads.
    public var keys: [String] {
        func keys(_ node: Node) -> [String] {
            switch node {
            case .literal: []
            case .name(let name): name == "now" || name == "index" ? [] : [name]
            case .call("has", let args): if case .literal(.text(let key)) = args[0], key != "now", key != "index" { [key] } else { [] }
            case .negate(let operand), .not(let operand): keys(operand)
            case .binary(_, let left, let right): keys(left) + keys(right)
            case .conditional(let test, let then, let otherwise): keys(test) + keys(then) + keys(otherwise)
            case .call(_, let args): args.flatMap(keys)
            }
        }
        return root.map(keys) ?? []
    }

    /// The text literals the expression can return as they are, such as both branches of a condition.
    public var resultTexts: [String] {
        func texts(_ node: Node) -> [String] {
            switch node {
            case .literal(.text(let text)): [text]
            case .conditional(_, let then, let otherwise), .binary("??", let then, let otherwise): texts(then) + texts(otherwise)
            default: []
            }
        }
        return root.map(texts) ?? []
    }

    public var clock: Clock {
        func clock(_ node: Node) -> Clock {
            switch node {
            case .literal: return .none
            case .name(let name): return name == "now" || name == DataKey.dateNow ? .day : .none
            case .negate(let operand), .not(let operand): return clock(operand)
            case .binary(_, let left, let right): return max(clock(left), clock(right))
            case .conditional(let test, let then, let otherwise): return max(clock(test), clock(then), clock(otherwise))
            case .call(let name, let args):
                let own: Clock = switch name {
                case "minute": .minute
                case "hour": .hour
                case "calendarURL": .none
                case "format" where Self.carriesTime(args[0]) && Self.showsTime(Self.format(args[1])): .minute
                case _ where Self.functions[name]?.args.contains(.date) == true || name == "today" || name == "nextDate": .day
                default: .none
                }
                return args.map(clock).reduce(own, max)
            }
        }
        return root.map(clock) ?? .none
    }

    /// How often the value shown in the format changes with the clock alone: a time of day shown with its time
    /// changes every minute.
    public func clock(shownAs format: MiniAppValueFormat?) -> Clock {
        guard let root, Self.carriesTime(root), Self.showsTime(format) else { return clock }
        return .minute
    }

    /// Whether a date in the format shows its time of day: every format but `date` and `weekday` does.
    static func showsTime(_ format: MiniAppValueFormat?) -> Bool {
        format != .date && format != .weekday
    }

    private static func format(_ node: Node) -> MiniAppValueFormat? {
        if case .literal(.text(let style)) = node { MiniAppValueFormat(rawValue: style) } else { nil }
    }

    /// Whether the value can be a date at the current time of day: `now`, or a date `addDays` moves from it.
    private static func carriesTime(_ node: Node) -> Bool {
        switch node {
        case .name(let name): name == "now" || name == DataKey.dateNow
        case .call("addDays", let args): carriesTime(args[0])
        case .conditional(_, let then, let otherwise), .binary("??", let then, let otherwise): carriesTime(then) || carriesTime(otherwise)
        default: false
        }
    }
}


extension MiniAppExpression {
    struct Token {
        enum Kind { case number, text, name, symbol, end }
        var kind: Kind
        var text: String
        var number: Double = 0
        var value = ""
        var at: Int
    }

    private static let symbols = ["??", "==", "!=", "<=", ">=", "&&", "||", "+", "-", "*", "/", "%", "(", ")", ",", "?", ":", "<", ">", "!", "}"]
        .map { Array($0.utf16) }
    private static let comparisons: Set<String> = ["==", "!=", "<", "<=", ">", ">="]
    private static let reserved: Set<String> = ["and", "or", "not", "true", "false"]

    struct Lexer {
        let source: [UInt16]
        var index: Int
        /// No token may start past it, so a long template stops at the length limit instead of parsing on.
        let limit: Int

        static func isDigit(_ unit: UInt16) -> Bool { unit >= 48 && unit <= 57 }
        static func isNameStart(_ unit: UInt16) -> Bool { (unit >= 97 && unit <= 122) || (unit >= 65 && unit <= 90) || unit == 95 }
        static func isNamePart(_ unit: UInt16) -> Bool { isNameStart(unit) || isDigit(unit) }

        private func peek(_ at: Int) -> UInt16? { at < source.count ? source[at] : nil }
        private func text(_ range: Range<Int>) -> String { String(decoding: source[range], as: UTF16.self) }

        mutating func next() throws(MiniAppExpression.Error) -> Token {
            while let unit = peek(index), unit == 32 || unit == 9 || unit == 10 { index += 1 }
            let at = index
            guard let first = peek(at) else { return Token(kind: .end, text: "", at: at) }
            if at > limit { throw MiniAppExpression.Error(message: "longer than \(MiniAppExpression.maxLength) characters", at: limit - MiniAppExpression.maxLength) }
            if Self.isDigit(first) {
                var end = at
                while let unit = peek(end), Self.isDigit(unit) { end += 1 }
                if peek(end) == 46, let after = peek(end + 1), Self.isDigit(after) {
                    end += 1
                    while let unit = peek(end), Self.isDigit(unit) { end += 1 }
                }
                let literal = text(at..<end)
                let value = Double(literal) ?? 0
                if value >= MiniAppExpression.magnitude { throw MiniAppExpression.Error(message: "number too large", at: at) }
                index = end
                return Token(kind: .number, text: literal, number: value, at: at)
            }
            if first == 34 || first == 39 {
                var value: [UInt16] = []
                var end = at + 1
                while let unit = peek(end), unit != first {
                    if unit == 92, end + 1 < source.count { end += 1 }
                    value.append(source[end])
                    end += 1
                }
                if end >= source.count { throw MiniAppExpression.Error(message: "unclosed text: add the closing quote", at: at) }
                index = end + 1
                return Token(kind: .text, text: text(at..<end + 1), value: String(decoding: value, as: UTF16.self), at: at)
            }
            if Self.isNameStart(first) {
                var end = at
                while let unit = peek(end), Self.isNamePart(unit) { end += 1 }
                while peek(end) == 46, let after = peek(end + 1), Self.isNamePart(after) {
                    end += 1
                    while let unit = peek(end), Self.isNamePart(unit) { end += 1 }
                }
                index = end
                return Token(kind: .name, text: text(at..<end), at: at)
            }
            for symbol in MiniAppExpression.symbols where source[at...].starts(with: symbol) {
                index = at + symbol.count
                return Token(kind: .symbol, text: String(decoding: symbol, as: UTF16.self), at: at)
            }
            if first == 61 { throw MiniAppExpression.Error(message: "use == to compare", at: at) }
            throw MiniAppExpression.Error(message: "unexpected character \"\(text(at..<at + 1))\"", at: at)
        }
    }

    struct Parser {
        var token: Token
        private var lexer: Lexer
        private var nesting = 0

        init(_ source: [UInt16], start: Int) throws(MiniAppExpression.Error) {
            lexer = Lexer(source: source, index: start, limit: start + MiniAppExpression.maxLength)
            token = try lexer.next()
        }

        private mutating func advance() throws(MiniAppExpression.Error) -> Token {
            let current = token
            token = try lexer.next()
            return current
        }

        private func isAt(_ text: String) -> Bool {
            (token.kind == .symbol || token.kind == .name) && token.text == text
        }

        private mutating func enter() throws(MiniAppExpression.Error) {
            nesting += 1
            if nesting > MiniAppExpression.maxDepth {
                throw MiniAppExpression.Error(message: "nests deeper than \(MiniAppExpression.maxDepth) levels", at: token.at)
            }
        }

        mutating func expression() throws(MiniAppExpression.Error) -> Node {
            try enter()
            defer { nesting -= 1 }
            let test = try coalesce()
            guard isAt("?") else { return test }
            _ = try advance()
            let then = try expression()
            guard isAt(":") else { throw MiniAppExpression.Error(message: "expected \":\" of \"condition ? then : else\"", at: token.at) }
            _ = try advance()
            return .conditional(test, then, try expression())
        }

        private mutating func binary(_ operators: [String], as name: String? = nil,
                                     _ operand: (inout Parser) throws(MiniAppExpression.Error) -> Node) throws(MiniAppExpression.Error) -> Node {
            var left = try operand(&self)
            while operators.contains(where: { isAt($0) }) {
                let op = try advance().text
                left = .binary(name ?? op, left, try operand(&self))
            }
            return left
        }

        private mutating func coalesce() throws(MiniAppExpression.Error) -> Node {
            try binary(["??"]) { parser throws(MiniAppExpression.Error) in try parser.or() }
        }

        private mutating func or() throws(MiniAppExpression.Error) -> Node {
            try binary(["or", "||"], as: "or") { parser throws(MiniAppExpression.Error) in try parser.and() }
        }

        private mutating func and() throws(MiniAppExpression.Error) -> Node {
            try binary(["and", "&&"], as: "and") { parser throws(MiniAppExpression.Error) in try parser.not() }
        }

        private mutating func not() throws(MiniAppExpression.Error) -> Node {
            guard isAt("not") || isAt("!") else { return try comparison() }
            _ = try advance()
            try enter()
            defer { nesting -= 1 }
            return .not(try not())
        }

        private mutating func comparison() throws(MiniAppExpression.Error) -> Node {
            let left = try additive()
            guard token.kind == .symbol, MiniAppExpression.comparisons.contains(token.text) else { return left }
            let op = try advance().text
            let right = try additive()
            if token.kind == .symbol, MiniAppExpression.comparisons.contains(token.text) {
                throw MiniAppExpression.Error(message: "comparisons do not chain; join them with and", at: token.at)
            }
            return .binary(op, left, right)
        }

        private mutating func additive() throws(MiniAppExpression.Error) -> Node {
            try binary(["+", "-"]) { parser throws(MiniAppExpression.Error) in try parser.multiplicative() }
        }

        private mutating func multiplicative() throws(MiniAppExpression.Error) -> Node {
            try binary(["*", "/", "%"]) { parser throws(MiniAppExpression.Error) in try parser.unary() }
        }

        private mutating func unary() throws(MiniAppExpression.Error) -> Node {
            guard isAt("-") else { return try primary() }
            _ = try advance()
            try enter()
            defer { nesting -= 1 }
            return .negate(try unary())
        }

        private mutating func primary() throws(MiniAppExpression.Error) -> Node {
            let current = try advance()
            switch current.kind {
            case .number:
                return .literal(.number(current.number))
            case .text:
                return .literal(.text(current.value))
            case .name:
                if current.text == "true" || current.text == "false" { return .literal(.bool(current.text == "true")) }
                if MiniAppExpression.reserved.contains(current.text) {
                    throw MiniAppExpression.Error(message: "\"\(current.text)\" needs a value before it", at: current.at)
                }
                guard isAt("(") else { return .name(current.text) }
                guard let signature = MiniAppExpression.functions[current.text] else {
                    throw MiniAppExpression.Error(message: "unknown function \"\(current.text)\"", at: current.at)
                }
                _ = try advance()
                var args: [Node] = []
                if !isAt(")") {
                    args.append(try expression())
                    while isAt(",") {
                        _ = try advance()
                        args.append(try expression())
                    }
                }
                guard isAt(")") else { throw MiniAppExpression.Error(message: "expected \",\" or \")\"", at: token.at) }
                _ = try advance()
                let least = signature.args.count - signature.optional
                let most = signature.variadic ? Int.max : signature.args.count
                if args.count < least || args.count > most {
                    let count = least == most ? "\(least)" : most == .max ? "at least \(least)" : "\(least) or \(most)"
                    throw MiniAppExpression.Error(message: "\(current.text)() takes \(count) argument\(count == "1" ? "" : "s")", at: current.at)
                }
                if current.text == "has" {
                    guard case .literal(.text(let key)) = args[0], !key.isEmpty else {
                        throw MiniAppExpression.Error(message: "has() takes a data key in quotes, such as has(\"health.steps.today\")", at: current.at)
                    }
                }
                if current.text == "item" {
                    guard case .literal(.text(let query)) = args[0], !query.isEmpty, case .literal(.text(let field)) = args[2], !field.isEmpty else {
                        throw MiniAppExpression.Error(message: "item() takes a query name and a field in quotes, such as item(\"shifts\", index + 1, \"title\")", at: current.at)
                    }
                }
                return .call(current.text, args)
            case .symbol where current.text == "(":
                let inner = try expression()
                guard isAt(")") else { throw MiniAppExpression.Error(message: "expected \")\"", at: token.at) }
                _ = try advance()
                return inner
            case .end:
                throw MiniAppExpression.Error(message: "expected a value", at: current.at)
            case .symbol:
                throw MiniAppExpression.Error(message: "unexpected \"\(current.text)\"", at: current.at)
            }
        }
    }
}


/// Calendar arithmetic on days since 1970-01-01 in the proleptic Gregorian calendar, with time zone offsets from
/// the system, so it gives the same days as the Executor app's preview.
enum CivilCalendar {
    static func floorDiv(_ x: Int, _ y: Int) -> Int {
        let quotient = x / y
        return (x % y != 0 && (x < 0) != (y < 0)) ? quotient - 1 : quotient
    }

    static func days(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let doy = floorDiv(153 * (month + (month > 2 ? -3 : 9)) + 2, 5) + day - 1
        let doe = yoe * 365 + floorDiv(yoe, 4) - floorDiv(yoe, 100) + doy
        return era * 146_097 + doe - 719_468
    }

    static func civil(_ days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = floorDiv(doe - floorDiv(doe, 1460) + floorDiv(doe, 36524) - floorDiv(doe, 146_096), 365)
        let doy = doe - (365 * yoe + floorDiv(yoe, 4) - floorDiv(yoe, 100))
        let mp = floorDiv(5 * doy + 2, 153)
        let day = doy - floorDiv(153 * mp + 2, 5) + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }

    static func isLeap(_ year: Int) -> Bool { (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 }

    static func inRange(_ days: Int) -> Bool { (1...9999).contains(civil(days).year) }

    struct Local {
        var days: Int
        var seconds: Int
        var fraction: Double
    }

    static func local(_ date: Date, in timeZone: TimeZone) -> Local {
        let instant = date.timeIntervalSince1970
        let whole = instant.rounded(.down)
        let shifted = Int(whole) + timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: whole))
        let days = floorDiv(shifted, 86_400)
        return Local(days: days, seconds: shifted - days * 86_400, fraction: instant - whole)
    }

    /// The instant of a local time: the earlier one when the clock repeats it, the end of the gap when the clock
    /// skips it (a day that starts at 01:00 starts there).
    static func instant(days: Int, seconds: Int, in timeZone: TimeZone) -> Date {
        let wall = days * 86_400 + seconds
        func offset(_ instant: Int) -> Int { timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(instant))) }
        let before = wall - offset(wall - 86_400), after = wall - offset(wall + 86_400)
        let instant = [before, after].filter { $0 + offset($0) == wall }.min() ?? before
        return Date(timeIntervalSince1970: Double(instant))
    }
}


extension MiniAppExpression {
    private static func floored(_ value: Double) -> Double { value.rounded(.down) }
    private static func isWhole(_ value: Double) -> Bool { value.isFinite && value.rounded(.towardZero) == value }
    private static func bounded(_ value: Double) -> MiniAppValue? { abs(value) < magnitude ? .number(value) : nil }

    /// The value as plain text: numbers without grouping and with up to 6 fraction digits, dates as YYYY-MM-DD.
    public static func plainText(_ value: MiniAppValue, timeZone: TimeZone) -> String {
        switch value {
        case .text(let text): return text
        case .bool(let flag): return flag ? "true" : "false"
        case .date(let date):
            let (year, month, day) = CivilCalendar.civil(CivilCalendar.local(date, in: timeZone).days)
            func pad(_ number: Int, _ width: Int) -> String {
                let digits = String(number)
                return String(repeating: "0", count: max(0, width - digits.count)) + digits
            }
            return (year < 0 ? "-" : "") + pad(abs(year), 4) + "-" + pad(month, 2) + "-" + pad(day, 2)
        case .number(let number):
            if isWhole(number) { return String(Int64(number)) }
            let whole: Double, millionths: Double
            if abs(number) * 1e6 < 0x1p53 {
                let scaled = floored(abs(number) * 1e6 + 0.5)
                (whole, millionths) = (floored(scaled / 1e6), scaled - floored(scaled / 1e6) * 1e6)
            } else {
                (whole, millionths) = (floored(abs(number)), floored((abs(number) - floored(abs(number))) * 1e6 + 0.5))
            }
            var fraction = String(Int64(millionths))
            fraction = String(repeating: "0", count: 6 - fraction.count) + fraction
            while fraction.hasSuffix("0") { fraction.removeLast() }
            let sign = number < 0 && whole + millionths > 0 ? "-" : ""
            return sign + String(Int64(whole)) + (fraction.isEmpty ? "" : "." + fraction)
        }
    }

    private static func compare(_ op: String, _ left: MiniAppValue, _ right: MiniAppValue) -> MiniAppValue? {
        if op == "==" || op == "!=" {
            let same = if case .text(let l) = left, case .text(let r) = right { l.utf16.elementsEqual(r.utf16) } else { left == right }
            return .bool(same == (op == "=="))
        }
        let order: Int
        switch (left, right) {
        case (.number(let l), .number(let r)): order = l < r ? -1 : l > r ? 1 : 0
        case (.date(let l), .date(let r)): order = l < r ? -1 : l > r ? 1 : 0
        case (.text(let l), .text(let r)): order = l.utf16.lexicographicallyPrecedes(r.utf16) ? -1 : l.utf16.elementsEqual(r.utf16) ? 0 : 1
        default: return nil
        }
        return switch op {
        case "<": .bool(order < 0)
        case "<=": .bool(order <= 0)
        case ">": .bool(order > 0)
        default: .bool(order >= 0)
        }
    }

    private static func arithmetic(_ op: String, _ left: MiniAppValue, _ right: MiniAppValue, timeZone: TimeZone) -> MiniAppValue? {
        if op == "+" {
            switch (left, right) {
            case (.text, _), (_, .text): return .text(plainText(left, timeZone: timeZone) + plainText(right, timeZone: timeZone))
            default: break
            }
        }
        guard case .number(let l) = left, case .number(let r) = right else { return nil }
        switch op {
        case "+": return bounded(l + r)
        case "-": return bounded(l - r)
        case "*": return bounded(l * r)
        case "/": return r == 0 ? nil : bounded(l / r)
        default: return r == 0 ? nil : bounded(l - r * floored(l / r))
        }
    }

    /// The key `item(query, slot, field)` reads.
    static func itemKey(_ query: String, _ slot: Int, _ field: String) -> String {
        "\(MiniAppQueries.prefix)\(query).\(slot).\(field)"
    }

    static func evaluate(_ node: Node, in context: DataContext) -> MiniAppValue? {
        switch node {
        case .literal(let value):
            return value
        case .name(let name):
            if name == "now" || name == DataKey.dateNow { return .date(context.date) }
            if name == "index" { return context.index.map { .number(Double($0)) } }
            return switch context.value(for: name) {
            case .number(let number)?: bounded(number)
            case .text(let text)?: .text(text)
            case .date(let date)?: .date(date)
            case nil: nil
            }
        case .negate(let operand):
            guard case .number(let number)? = evaluate(operand, in: context) else { return nil }
            return .number(-number + 0)
        case .not(let operand):
            return .bool(!(evaluate(operand, in: context)?.isTruthy ?? false))
        case .conditional(let test, let then, let otherwise):
            return evaluate(evaluate(test, in: context)?.isTruthy == true ? then : otherwise, in: context)
        case .binary("and", let left, let right):
            return .bool((evaluate(left, in: context)?.isTruthy ?? false) && (evaluate(right, in: context)?.isTruthy ?? false))
        case .binary("or", let left, let right):
            return .bool((evaluate(left, in: context)?.isTruthy ?? false) || (evaluate(right, in: context)?.isTruthy ?? false))
        case .binary("??", let left, let right):
            return evaluate(left, in: context) ?? evaluate(right, in: context)
        case .binary(let op, let left, let right):
            guard let left = evaluate(left, in: context), let right = evaluate(right, in: context) else { return nil }
            return comparisons.contains(op) ? compare(op, left, right) : arithmetic(op, left, right, timeZone: context.timeZone)
        case .call("format", let args):
            guard case .text(let style)? = evaluate(args[1], in: context), let format = MiniAppValueFormat(rawValue: style) else { return nil }
            return text(of: args[0], in: context, as: format).map(MiniAppValue.text)
        case .call("item", let args):
            guard case .literal(.text(let query)) = args[0], case .literal(.text(let field)) = args[2],
                  case .number(let slot)? = evaluate(args[1], in: context), slot >= 1, slot < magnitude, slot.rounded() == slot else { return nil }
            return evaluate(.name(itemKey(query, Int(slot), field)), in: context)
        case .call(let name, let args):
            return call(name, args.map { evaluate($0, in: context) }, in: context)
        }
    }

    private static func text(of node: Node, in context: DataContext, as format: MiniAppValueFormat?) -> String? {
        guard format == .unit else { return evaluate(node, in: context).map { context.format($0, as: format) } }
        let (value, key) = sourced(node, in: context)
        guard let value else { return nil }
        return key.map { context.format(key: $0, as: .unit) } ?? context.format(value, as: .unit)
    }

    /// The value, with the data key it is when the node returns a key's value unchanged: the key itself, the branch a
    /// condition takes or the side of `??` that has a value.
    private static func sourced(_ node: Node, in context: DataContext) -> (value: MiniAppValue?, key: String?) {
        switch node {
        case .name(let name) where name != "now" && name != "index":
            return (evaluate(node, in: context), name)
        case .conditional(let test, let then, let otherwise):
            return sourced(evaluate(test, in: context)?.isTruthy == true ? then : otherwise, in: context)
        case .binary("??", let left, let right):
            let first = sourced(left, in: context)
            return first.value == nil ? sourced(right, in: context) : first
        default:
            return (evaluate(node, in: context), nil)
        }
    }

    private static let nameLists = Mutex<[String: [String]]>([:])

    private static func names(weekday: Bool, _ number: Double, style: String, locale: Locale) -> String? {
        guard styles.contains(style), isWhole(number), number >= 1, number <= (weekday ? 7 : 12) else { return nil }
        let id = "\(weekday) \(style) \(locale.identifier)"
        let list = nameLists.withLock { $0[id] } ?? {
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            let list: [String]
            if weekday {
                let sundayFirst = switch style {
                case "short": calendar.shortStandaloneWeekdaySymbols
                case "narrow": calendar.veryShortStandaloneWeekdaySymbols
                default: calendar.standaloneWeekdaySymbols
                }
                list = Array(sundayFirst.dropFirst()) + sundayFirst.prefix(1)
            } else {
                list = switch style {
                case "short": calendar.shortStandaloneMonthSymbols
                case "narrow": calendar.veryShortStandaloneMonthSymbols
                default: calendar.standaloneMonthSymbols
                }
            }
            nameLists.withLock { $0[id] = list }
            return list
        }()
        return list[Int(number) - 1]
    }

    private static func call(_ name: String, _ args: [MiniAppValue?], in context: DataContext) -> MiniAppValue? {
        func number(_ index: Int) -> Double? {
            if index < args.count, case .number(let value)? = args[index] { value } else { nil }
        }
        func whole(_ index: Int) -> Int? {
            number(index).flatMap { isWhole($0) ? Int($0) : nil }
        }
        func date(_ index: Int) -> Date? {
            guard index < args.count else { return context.date }
            if case .date(let value)? = args[index] { return value }
            return nil
        }
        let timeZone = context.timeZone
        func today() -> Int { CivilCalendar.local(context.date, in: timeZone).days }
        func startOf(_ days: Int) -> MiniAppValue { .date(CivilCalendar.instant(days: days, seconds: 0, in: timeZone)) }
        func civil(_ year: Int, _ month: Int, _ day: Int) -> Int? {
            let months = year * 12 + month - 1
            let year = CivilCalendar.floorDiv(months, 12)
            let days = CivilCalendar.days(year: year, month: months - year * 12 + 1, day: 1) + day - 1
            return CivilCalendar.inRange(days) ? days : nil
        }
        switch name {
        case "min", "max":
            let numbers = args.compactMap { value -> Double? in if case .number(let number)? = value { number } else { nil } }
            guard numbers.count == args.count else { return nil }
            return .number(name == "min" ? numbers.min()! : numbers.max()!)
        case "abs", "floor", "ceil":
            guard let value = number(0) else { return nil }
            return .number((name == "abs" ? abs(value) : name == "floor" ? value.rounded(.down) : value.rounded(.up)) + 0)
        case "round":
            guard let value = number(0), let digits = args.count > 1 ? whole(1) : 0, (0...6).contains(digits) else { return nil }
            let factor = pow(10, Double(digits))
            let sign: Double = value > 0 ? 1 : value < 0 ? -1 : 0
            return bounded(sign * floored(abs(value) * factor + 0.5) / factor + 0)
        case "clamp":
            guard let value = number(0), let low = number(1), let high = number(2), low <= high else { return nil }
            return .number(min(high, max(low, value)))
        case "today":
            return startOf(today())
        case "date":
            guard let year = whole(0), let month = whole(1), let day = whole(2), let days = civil(year, month, day) else { return nil }
            return startOf(days)
        case "nextDate":
            guard let month = whole(0), let day = whole(1) else { return nil }
            let year = CivilCalendar.civil(today()).year
            guard let days = civil(year, month, day) else { return nil }
            guard let next = days >= today() ? days : civil(year + 1, month, day) else { return nil }
            return startOf(next)
        case "daysUntil":
            guard let value = date(0) else { return nil }
            return .number(Double(CivilCalendar.local(value, in: timeZone).days - today()))
        case "daysBetween":
            guard let from = date(0), let to = date(1) else { return nil }
            return .number(Double(CivilCalendar.local(to, in: timeZone).days - CivilCalendar.local(from, in: timeZone).days))
        case "addDays":
            guard let value = date(0), let count = whole(1) else { return nil }
            let local = CivilCalendar.local(value, in: timeZone)
            guard CivilCalendar.inRange(local.days + count) else { return nil }
            return .date(CivilCalendar.instant(days: local.days + count, seconds: local.seconds, in: timeZone).addingTimeInterval(local.fraction))
        case "calendarURL":
            guard let seconds = date(0)?.timeIntervalSinceReferenceDate.rounded(.down), abs(seconds) < magnitude else { return nil }
            return .text("calshow:\(Int(seconds))")
        case "reminderURL":
            guard case .text(let id)? = args[0], !id.isEmpty else { return nil }
            return .text("x-apple-reminderkit://REMCDReminder/\(id)")
        case "weekdayName", "monthName":
            guard let value = number(0) else { return nil }
            let style: String
            if args.count > 1 {
                guard case .text(let given)? = args[1] else { return nil }
                style = given
            } else {
                style = "long"
            }
            return names(weekday: name == "weekdayName", value, style: style, locale: context.locale).map(MiniAppValue.text)
        case "text":
            return args[0].map { .text(plainText($0, timeZone: timeZone)) }
        case "has":
            guard case .text(let key)? = args[0] else { return nil }
            if key == "now" || key == DataKey.dateNow { return .bool(true) }
            if key == "index" { return .bool(context.index != nil) }
            return .bool(context.value(for: key) != nil)
        case "pad":
            guard let value = whole(0), let width = whole(1), (1...10).contains(width) else { return nil }
            let digits = String(abs(value))
            return .text((value < 0 ? "-" : "") + String(repeating: "0", count: max(0, width - digits.count)) + digits)
        default:
            break
        }
        guard let value = date(0) else { return nil }
        let local = CivilCalendar.local(value, in: timeZone)
        let (year, month, day) = CivilCalendar.civil(local.days)
        let weekday = local.days + 3 - CivilCalendar.floorDiv(local.days + 3, 7) * 7 + 1
        let thursday = local.days - weekday + 4
        let weekYear = CivilCalendar.civil(thursday).year
        let result = switch name {
        case "day": day
        case "month": month
        case "year": year
        case "weekday": weekday
        case "week": CivilCalendar.floorDiv(thursday - CivilCalendar.days(year: weekYear, month: 1, day: 1), 7) + 1
        case "weekYear": weekYear
        case "dayOfYear": local.days - CivilCalendar.days(year: year, month: 1, day: 1) + 1
        case "daysInYear": CivilCalendar.isLeap(year) ? 366 : 365
        case "daysInMonth": CivilCalendar.days(year: month == 12 ? year + 1 : year, month: month == 12 ? 1 : month + 1, day: 1)
            - CivilCalendar.days(year: year, month: month, day: 1)
        case "hour": local.seconds / 3600
        default: local.seconds / 60 % 60
        }
        return .number(Double(result))
    }
}


extension MiniAppExpression {
    /// The types the expression's branches can result in, leaving out combinations that give no value, and its
    /// problems; `name` types a data key, `index` or `state.<name>` and reports a problem with it.
    public func check(name: (String) -> (type: ValueType, issue: String?)) -> (types: [ValueType], issues: [String]) {
        var issues: [String] = []
        func fits(_ type: ValueType, _ wanted: ValueType) -> Bool { type == wanted || type == .any || wanted == .any }
        func describe(_ type: ValueType) -> String {
            switch type {
            case .bool: "true or false"
            case .any: "a value"
            case .text: "text"
            case .number, .date: "a \(type.rawValue)"
            }
        }
        func unique(_ types: [ValueType]) -> [ValueType] {
            types.reduce(into: []) { found, type in if !found.contains(type) { found.append(type) } }
        }
        func plus(_ l: ValueType, _ r: ValueType) -> ValueType? {
            if l == .text || r == .text { return .text }
            if fits(l, .number) && fits(r, .number) { return l == .any || r == .any ? .any : .number }
            return nil
        }
        func visit(_ node: Node) -> (type: ValueType, results: [ValueType]) {
            func leaf(_ type: ValueType) -> (type: ValueType, results: [ValueType]) { (type, [type]) }
            func returning(_ type: ValueType, when operands: [(results: [ValueType], wanted: ValueType)]) -> (type: ValueType, results: [ValueType]) {
                (type, operands.allSatisfy { operand in operand.results.contains { fits($0, operand.wanted) } } ? [type] : [])
            }
            switch node {
            case .literal(.number): return leaf(.number)
            case .literal(.text): return leaf(.text)
            case .literal(.bool): return leaf(.bool)
            case .literal(.date): return leaf(.date)
            case .name(let key):
                if key == "now" || key == DataKey.dateNow { return leaf(.date) }
                let found = name(key)
                if let issue = found.issue { issues.append(issue) }
                return leaf(found.type)
            case .not(let operand):
                _ = visit(operand)
                return leaf(.bool)
            case .negate(let operand):
                let operand = visit(operand)
                if !fits(operand.type, .number) { issues.append("- needs a number, not \(describe(operand.type))") }
                return returning(.number, when: [(operand.results, .number)])
            case .conditional(let test, let then, let otherwise):
                _ = visit(test)
                let (a, b) = (visit(then), visit(otherwise))
                return (a.type == b.type ? a.type : .any, unique(a.results + b.results))
            case .binary(let op, let left, let right):
                let (l, r) = (visit(left), visit(right))
                switch op {
                case "and", "or", "==", "!=": return leaf(.bool)
                case "??": return (l.type == r.type ? l.type : .any, unique(l.results + r.results))
                case "<", "<=", ">", ">=":
                    if l.type == .bool || r.type == .bool || (l.type != .any && r.type != .any && l.type != r.type) {
                        issues.append("\(op) compares two numbers, texts or dates, not \(describe(l.type)) and \(describe(r.type))")
                    }
                    return leaf(.bool)
                case "+":
                    let results = unique(l.results.flatMap { a in r.results.compactMap { b in plus(a, b) } })
                    guard let type = plus(l.type, r.type) else {
                        issues.append("+ adds numbers or joins text, not \(describe(l.type)) and \(describe(r.type))")
                        return (.any, results)
                    }
                    return (type, results)
                default:
                    if !fits(l.type, .number) || !fits(r.type, .number) {
                        issues.append("\(op) needs numbers, not \(describe(l.type)) and \(describe(r.type))")
                    }
                    return returning(.number, when: [(l.results, .number), (r.results, .number)])
                }
            case .call("has", let args):
                if case .literal(.text(let key)) = args[0], key != "now", key != DataKey.dateNow, let issue = name(key).issue { issues.append(issue) }
                return leaf(.bool)
            case .call("item", let args):
                let slot = visit(args[1])
                if !fits(slot.type, .number) { issues.append("item() argument 2 must be a number, not \(describe(slot.type))") }
                guard case .literal(.text(let query)) = args[0], case .literal(.text(let field)) = args[2] else { return leaf(.any) }
                let found = name(Self.itemKey(query, 1, field))
                if let issue = found.issue { issues.append(issue) }
                return leaf(found.type)
            case .call(let function, let args):
                let signature = Self.functions[function]!
                var operands: [(results: [ValueType], wanted: ValueType)] = []
                for (index, arg) in args.enumerated() {
                    let wanted = signature.args[min(index, signature.args.count - 1)]
                    let operand = visit(arg)
                    operands.append((operand.results, wanted))
                    if !fits(operand.type, wanted) {
                        issues.append("\(function)() argument \(index + 1) must be \(describe(wanted)), not \(describe(operand.type))")
                    }
                    guard case .literal(.text(let literal)) = arg, index == 1 else { continue }
                    if function == "weekdayName" || function == "monthName", !Self.styles.contains(literal) {
                        issues.append("\(function)() style must be \(Self.styles.joined(separator: ", "))")
                    }
                    if function == "format", MiniAppValueFormat(rawValue: literal) == nil {
                        issues.append("unknown format \"\(literal)\"; use one of \(MiniAppValueFormat.allCases.map(\.rawValue).joined(separator: ", "))")
                    }
                }
                return returning(signature.returns, when: operands)
            }
        }
        guard let root else { return ([.any], error.map { [$0.message] } ?? []) }
        let types = visit(root).results
        var seen = Set<String>()
        return (types, issues.filter { seen.insert($0).inserted })
    }
}
