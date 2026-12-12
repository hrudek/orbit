import Foundation

/// Text with placeholders: `{key}` or `{key:format}` inserts a data value, `{{` and `}}` are
/// literal braces. Anything else is literal text.
public struct TextTemplate: Hashable, Sendable {
    /// Shown for a value that is missing or expired.
    public static let missing = "–"

    public enum Part: Hashable, Sendable {
        case literal(String)
        case value(key: String, format: MiniAppValueFormat?)
    }

    public enum ParseError: Error, Equatable {
        case unclosedPlaceholder
        case unmatchedClosingBrace
        case emptyKey
        case unknownFormat(String)
    }

    public let parts: [Part]

    public init(_ text: String) throws {
        var parts: [Part] = []
        var literal = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if character == "{" {
                if next < text.endIndex, text[next] == "{" {
                    literal.append("{")
                    index = text.index(after: next)
                    continue
                }
                guard let close = text[next...].firstIndex(of: "}") else { throw ParseError.unclosedPlaceholder }
                let body = text[next..<close]
                let pieces = body.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                let key = pieces[0].trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty, !key.contains("{") else { throw ParseError.emptyKey }
                var format: MiniAppValueFormat?
                if pieces.count == 2 {
                    let name = pieces[1].trimmingCharacters(in: .whitespaces)
                    guard let known = MiniAppValueFormat(rawValue: name) else { throw ParseError.unknownFormat(name) }
                    format = known
                }
                if !literal.isEmpty {
                    parts.append(.literal(literal))
                    literal = ""
                }
                parts.append(.value(key: key, format: format))
                index = text.index(after: close)
            } else if character == "}" {
                guard next < text.endIndex, text[next] == "}" else { throw ParseError.unmatchedClosingBrace }
                literal.append("}")
                index = text.index(after: next)
            } else {
                literal.append(character)
                index = next
            }
        }
        if !literal.isEmpty {
            parts.append(.literal(literal))
        }
        self.parts = parts
    }

    public var keys: [String] {
        parts.compactMap { part in
            if case .value(let key, _) = part { key } else { nil }
        }
    }

    public func render(in context: DataContext) -> String {
        parts.map { part in
            switch part {
            case .literal(let text): text
            case .value(let key, let format): context.value(for: key).map { context.format($0, as: format) } ?? Self.missing
            }
        }.joined()
    }

    /// Renders `text`; a template that does not parse is shown as written, so a broken manifest
    /// still shows something (the validator reports it).
    public static func render(_ text: String, in context: DataContext) -> String {
        (try? TextTemplate(text).render(in: context)) ?? text
    }
}
