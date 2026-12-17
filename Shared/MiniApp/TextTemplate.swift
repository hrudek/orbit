import Foundation
import Synchronization

public struct TextTemplate: Hashable, Sendable {
    public static let missing = "–"

    public enum Part: Hashable, Sendable {
        case literal(String)
        case value(key: String, format: MiniAppValueFormat?)
        case expression(MiniAppExpression, format: MiniAppValueFormat?)
    }

    public enum ParseError: Error, Equatable {
        case unclosedPlaceholder
        case unmatchedClosingBrace
        case emptyKey
        case unknownFormat(String)
        case invalidExpression(String)
    }

    public let parts: [Part]

    public init(_ text: String) throws {
        let units = Array(text.utf16)
        func string(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        func format(_ range: Range<Int>) throws -> MiniAppValueFormat {
            let name = string(range).trimmingCharacters(in: .whitespaces)
            guard let known = MiniAppValueFormat(rawValue: name) else { throw ParseError.unknownFormat(name) }
            return known
        }
        let open: UInt16 = 123, close: UInt16 = 125, colon: UInt16 = 58, equals: UInt16 = 61
        var parts: [Part] = []
        var literal: [UInt16] = []
        func flush() {
            if !literal.isEmpty { parts.append(.literal(String(decoding: literal, as: UTF16.self))) }
            literal = []
        }
        var index = 0
        while index < units.count {
            let unit = units[index]
            let next = index + 1 < units.count ? units[index + 1] : nil
            if unit == open, next == open {
                literal.append(open)
                index += 2
            } else if unit == open, next == equals {
                let (expression, end) = try Self.expression(units, from: index + 2)
                var style: MiniAppValueFormat?
                var closing = end.at
                if end.kind == .symbol, end.text == ":" {
                    guard let found = units[end.at...].firstIndex(of: close) else { throw ParseError.unclosedPlaceholder }
                    style = try format(end.at + 1..<found)
                    closing = found
                } else if end.kind == .end {
                    throw ParseError.unclosedPlaceholder
                } else if end.kind != .symbol || end.text != "}" {
                    throw ParseError.invalidExpression("unexpected \"\(end.text)\"")
                }
                flush()
                parts.append(.expression(expression, format: style))
                index = closing + 1
            } else if unit == open {
                guard let found = units[(index + 1)...].firstIndex(of: close) else { throw ParseError.unclosedPlaceholder }
                let body = units[(index + 1)..<found]
                let separator = body.firstIndex(of: colon)
                let key = string((index + 1)..<(separator ?? found)).trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty, !key.contains("{") else { throw ParseError.emptyKey }
                let style = try separator.map { try format($0 + 1..<found) }
                flush()
                parts.append(.value(key: key, format: style))
                index = found + 1
            } else if unit == close {
                guard next == close else { throw ParseError.unmatchedClosingBrace }
                literal.append(close)
                index += 2
            } else {
                literal.append(unit)
                index += 1
            }
        }
        flush()
        self.parts = parts
    }

    private static func expression(_ units: [UInt16], from start: Int) throws(ParseError) -> (MiniAppExpression, MiniAppExpression.Token) {
        do {
            var parser = try MiniAppExpression.Parser(units, start: start)
            let node = try parser.expression()
            let end = parser.token
            let body = String(decoding: units[start..<min(end.at, units.count)], as: UTF16.self)
            let checked = try MiniAppExpression.finish(node, length: end.at - start, at: start)
            return (MiniAppExpression(source: "=" + body, root: checked), end)
        } catch {
            throw ParseError.invalidExpression(error.message)
        }
    }

    public var keys: [String] {
        parts.flatMap { part -> [String] in
            switch part {
            case .literal: []
            case .value(let key, _): [key]
            case .expression(let expression, _): expression.keys
            }
        }
    }

    /// How often the text changes with the clock alone.
    public var clock: MiniAppExpression.Clock {
        parts.map { part -> MiniAppExpression.Clock in
            switch part {
            case .literal: .none
            case .value(let key, let format): key != DataKey.dateNow ? .none : MiniAppExpression.showsTime(format) ? .minute : .day
            case .expression(let expression, let format): expression.clock(shownAs: format)
            }
        }.max() ?? .none
    }

    public func render(in context: DataContext) -> String {
        parts.map { part in
            switch part {
            case .literal(let text): text
            case .value(let key, let format): context.format(key: key, as: format)
            case .expression(let expression, let format): expression.text(in: context, as: format) ?? Self.missing
            }
        }.joined()
    }

    private static let cache = Mutex<[[UInt8]: TextTemplate?]>([:])

    /// The parsed template, once per text.
    public static func parsed(_ text: String) -> TextTemplate? {
        let key = Array(text.utf8)
        if let found = cache.withLock({ $0[key] }) { return found }
        let template = try? TextTemplate(text)
        cache.withLock { cache in
            if cache.count > 1000 { cache.removeAll() }
            cache[key] = template
        }
        return template
    }

    public static func render(_ text: String, in context: DataContext) -> String {
        parsed(text)?.render(in: context) ?? text
    }
}
