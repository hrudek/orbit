import Foundation

/// Design check of a web app's page: how native it will look on the phone. Separate from validity: a manifest
/// with design errors still validates, saves and syncs. Same rules as integrations/executor-orbit/design.ts;
/// both run the shared fixtures in docs/fixtures/design.
public enum MiniAppDesign {
    public enum Severity: String, Sendable {
        case error, warning
    }

    public struct Issue: Hashable, Sendable, CustomStringConvertible {
        public var severity: Severity
        public var rule: String
        public var path: String
        public var message: String

        public var description: String { "\(path): \(message)" }
    }

    static let phoneWidth = 430.0
    static let minTextPx = 11.0
    static let manyColors = 6
    static let manyRecords = 5

    static let systemFamilies: Set<String> = [
        "-apple-system", "system-ui", "blinkmacsystemfont", "ui-sans-serif", "ui-serif", "ui-monospace", "ui-rounded",
        "sans-serif", "serif", "monospace", "inherit", "initial", "unset", "revert",
        "sf pro", "sf pro text", "sf pro display", "sf pro rounded", "sf mono", "sf compact", "new york",
        "helvetica neue", "helvetica", "arial", "segoe ui", "roboto", "noto sans", "ubuntu", "cantarell",
        "apple color emoji", "segoe ui emoji", "segoe ui symbol", "noto color emoji",
        "menlo", "monaco", "consolas", "courier", "courier new", "liberation mono",
    ]

    /// Design issues of a web app's page; none for a layout app.
    public static func issues(in manifest: MiniAppManifest) -> [Issue] {
        manifest.web.map { issues(inPage: $0.html) } ?? []
    }

    /// Errors first, at most one issue per rule, in the order of `rules`.
    public static func issues(inPage html: String) -> [Issue] {
        let markup = replacing(#"<!--[\s\S]*?-->"#, in: html, with: "")
        let page = Page(lower: markup.lowercased(), style: css(markup), script: blocks(markup, tag: "script").joined(separator: "\n"))
        return rules.compactMap { rule, severity, check in
            check(page).map { Issue(severity: severity, rule: rule, path: "web.html", message: $0) }
        }
    }

    struct Page {
        var lower: String
        var style: String
        var script: String
    }

    static let rules: [(String, Severity, @Sendable (Page) -> String?)] = [
        ("hover-only", .error, { hoverOnly($0.lower) }),
        ("fixed-width", .error, { fixedWidth($0.style) }),
        ("tiny-text", .error, { tinyText($0.style) }),
        ("viewport", .warning, { ownViewport($0.lower) }),
        ("font-family", .warning, { fontFamilies($0.style) }),
        ("colors", .warning, { hardCodedColors($0.style) }),
        ("website-chrome", .warning, { websiteChrome($0.lower) }),
        ("hover-states", .warning, { hoverStates($0.style) }),
        ("locale", .warning, { fixedLocale($0.script) }),
        ("sample-data", .warning, { sampleData($0.script) }),
        ("external-fetch", .warning, { externalFetch($0.script) }),
    ]

    static func hoverOnly(_ page: String) -> String? {
        guard contains(#"mouse(over|enter)"#, page), !contains(#"click|pointer|touch"#, page) else { return nil }
        return "reacts to mouseover/mouseenter but not to taps; a phone has no hover, handle click instead"
    }

    static func fixedWidth(_ style: String) -> String? {
        let unconditional = removeBracketed(style, opener: #"(?i)@(?:media|container)\b[^{]*\{"#)
        for match in matches(#"(?i)(?<![-\w])((?:min-)?width)\s*:\s*(\d+(?:\.\d+)?)(px|pt)\b"#, in: unconditional)
        where px(match[2], match[3]) > phoneWidth {
            return "\(match[1]): \(match[2])\(match[3]) is wider than the phone (\(Int(phoneWidth)) pt); use max-width or a percentage"
        }
        return nil
    }

    static func tinyText(_ style: String) -> String? {
        let sizes = matches(#"(?i)(?<![-\w])font-size\s*:\s*(\d*\.?\d+)(px|pt)\b"#, in: style)
            + matches(#"(?i)(?<![-\w])font\s*:[^;{}]*?(?<![\w.])(\d*\.?\d+)(px|pt)\b"#, in: style)
        for match in sizes {
            let size = px(match[1], match[2])
            if size > 0, size < minTextPx {
                return "text at \(match[1])\(match[2]) is unreadable on the phone; use at least \(Int(minTextPx)) px, better the inherited size"
            }
        }
        return nil
    }

    static func ownViewport(_ page: String) -> String? {
        guard contains(#"<meta\b[^>]*name\s*=\s*["']?viewport"#, page) else { return nil }
        return "Orbit sets the viewport and replaces this <meta name=\"viewport\">; leave it out"
    }

    static func fontFamilies(_ style: String) -> String? {
        let stacks = matches(#"(?i)(?<![-\w])font-family\s*:\s*([^;{}]*)"#, in: style).map { $0[1] }
            + matches(#"(?i)(?<![-\w])font\s*:[^;{}]*?(?<![\w.])\d*\.?\d+(?:px|pt|em|rem|%|vw|vh)(?:\s*/\s*[^\s;{}]+)?\s+([^;{}]*)"#, in: style)
            .map { $0[1] }
        var foreign: [String] = []
        for stack in stacks where !stack.contains("var(") {
            for family in stack.split(separator: ",", omittingEmptySubsequences: false) {
                var name = replacing("(?i)!important", in: String(family), with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                name = replacing(#"^["']|["']$"#, in: name, with: "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !name.isEmpty, !systemFamilies.contains(name), !foreign.contains(name) { foreign.append(name) }
            }
        }
        guard !foreign.isEmpty else { return nil }
        let names = foreign.prefix(3).map { "\"\($0)\"" }.joined(separator: ", ")
        return "font-family \(names) is not the system font; inherit Orbit's font (-apple-system / system-ui)"
    }

    static func hardCodedColors(_ style: String) -> String? {
        var colors: Set<String> = []
        for body in matches(#"\{([^{}]*)\}"#, in: style).map({ $0[1] }) {
            let declarations = removeBracketed(body, opener: #"(?i)var\("#)
            for match in matches(#"(?i)#(?:[0-9a-f]{8}|[0-9a-f]{6}|[0-9a-f]{3,4})\b|(?:rgb|hsl)a?\([^)]*\)"#, in: declarations) {
                colors.insert(replacing(#"\s+"#, in: match[0].lowercased(), with: ""))
            }
        }
        guard colors.count >= manyColors else { return nil }
        return "\(colors.count) hard-coded colors; use var(--orbit-text), var(--orbit-secondary), var(--orbit-tint) and the other theme colors so light and dark mode work"
    }

    static func websiteChrome(_ page: String) -> String? {
        var parts: [String] = []
        if blocks(page, tag: "header").contains(where: { contains(#"<img\b|<svg\b|logo"#, $0) }) { parts.append("a logo header") }
        if contains(#"<nav\b"#, page) { parts.append("<nav>") }
        if contains(#"<footer\b"#, page) { parts.append("<footer>") }
        guard !parts.isEmpty else { return nil }
        return "website chrome (\(parts.joined(separator: ", "))); an app screen starts with its content, Orbit shows the title and navigation"
    }

    static func hoverStates(_ style: String) -> String? {
        guard contains(#"(?i):hover\b"#, style), !contains(#"(?i):active\b"#, style) else { return nil }
        return ":hover without :active; a tap never hovers, give buttons and rows a pressed state with :active"
    }

    static func fixedLocale(_ script: String) -> String? {
        let pattern = #"(?:toLocale(?:Date|Time)?String|Intl\.\w+)\s*\(\s*(["'`])([A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*)\1"#
        guard let match = matches(pattern, in: script).first else { return nil }
        return "formats with the fixed locale \"\(match[2])\"; pass undefined so dates and numbers follow the device region"
    }

    static func sampleData(_ script: String) -> String? {
        guard !contains(#"orbit\s*\.\s*(?:data|executor)\b"#, script) else { return nil }
        let text = Array(script.utf16)
        for start in ranges(#"\[\s*\{"#, in: script).map(\.location) {
            let array = Array(text[start..<closing(text, from: start)])
            var records = 0
            var index = 1
            while index < array.count {
                while index < array.count, [unit(","), 32, 9, 10, 13].contains(array[index]) { index += 1 }
                guard index < array.count, array[index] == unit("{") else { break }
                records += 1
                index = closing(array, from: index)
            }
            let recordLike = #"\b(?:name|title|date|amount|price|time|start|end|due|total|category)\b["']?\s*:|\d{4}-\d{2}-\d{2}"#
            if records >= manyRecords, contains(recordLike, String(decoding: array, as: UTF16.self)) {
                return "\(records) hard-coded records and no orbit.data or orbit.executor call; real data comes from orbit.data (iOS sources) or orbit.executor (connected services)"
            }
        }
        return nil
    }

    static func externalFetch(_ script: String) -> String? {
        guard let match = matches(#"\bfetch\s*\(\s*["'`](https://[^/"'`$]+)"#, in: script).first else { return nil }
        return "fetches \(match[1]); for data prefer orbit.data (iOS sources) or orbit.executor (connected services)"
    }

    /// Style sheets and style attributes as CSS, without comments; attributes become `{...}` blocks.
    static func css(_ html: String) -> String {
        let attributes = matches(#"(?i)\sstyle\s*=\s*(?:"([^"]*)"|'([^']*)')"#, in: html).map { "{\($0[1].isEmpty ? $0[2] : $0[1])}" }
        return replacing(#"/\*[\s\S]*?\*/"#, in: (blocks(html, tag: "style") + attributes).joined(separator: "\n"), with: "")
    }

    static func blocks(_ html: String, tag: String) -> [String] {
        matches("(?i)<\(tag)\\b[^>]*>([\\s\\S]*?)</\(tag)\\s*>", in: html).map { $0[1] }
    }

    static func px(_ value: String, _ unit: String) -> Double {
        (Double(value) ?? 0) * (unit.lowercased() == "pt" ? 4.0 / 3.0 : 1)
    }

    static func unit(_ scalar: Unicode.Scalar) -> UInt16 {
        UInt16(scalar.value)
    }

    /// UTF-16 offset just past the bracket that closes the one at `start`, skipping quoted strings; the end if unclosed.
    static func closing(_ text: [UInt16], from start: Int) -> Int {
        let quotes: Set<UInt16> = [unit("\""), unit("'"), unit("`")]
        let opening: Set<UInt16> = [unit("("), unit("["), unit("{")]
        let closingBrackets: Set<UInt16> = [unit(")"), unit("]"), unit("}")]
        var depth = 0
        var index = start
        while index < text.count {
            let char = text[index]
            if quotes.contains(char) {
                index += 1
                while index < text.count, text[index] != char {
                    if text[index] == unit("\\") { index += 1 }
                    index += 1
                }
            } else if opening.contains(char) {
                depth += 1
            } else if closingBrackets.contains(char) {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
            index += 1
        }
        return text.count
    }

    /// The text without each match of `opener` (ending in a bracket) and the bracketed part it opens.
    static func removeBracketed(_ text: String, opener: String) -> String {
        var rest = Array(text.utf16)
        while let match = ranges(opener, in: String(decoding: rest, as: UTF16.self)).first {
            rest.removeSubrange(match.location..<closing(rest, from: match.location + match.length - 1))
        }
        return String(decoding: rest, as: UTF16.self)
    }

    static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    static func ranges(_ pattern: String, in text: String) -> [NSRange] {
        regex(pattern).matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    static func contains(_ pattern: String, _ text: String) -> Bool {
        regex(pattern).firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// Each match's groups, `""` for a group that did not take part.
    static func matches(_ pattern: String, in text: String) -> [[String]] {
        let string = text as NSString
        let expression = regex(pattern)
        return expression.matches(in: text, range: NSRange(location: 0, length: string.length)).map { match in
            (0...expression.numberOfCaptureGroups).map { group in
                let range = match.range(at: group)
                return range.location == NSNotFound ? "" : string.substring(with: range)
            }
        }
    }

    static func replacing(_ pattern: String, in text: String, with template: String) -> String {
        regex(pattern).stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
    }
}
