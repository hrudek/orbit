import Foundation

/// Design check of a web app's page: how native it will look on the phone. Separate from validity: a manifest
/// with design errors still validates, saves and syncs. Same rules as integrations/executor-orbit/design.ts;
/// both run the shared fixtures in docs/fixtures/design. Every pass is linear in the page size.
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
    static let hiddenTextPx = 2.0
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

    struct Declaration {
        var property: String
        var value: String
    }

    struct Block {
        var selector: String
        /// The preludes of the enclosing at-rules, such as "@media (hover: hover)", one per line.
        var atRules: String
        var conditional: Bool
        var declarations: [Declaration] = []

        var reveals: Bool {
            declarations.contains { declaration in
                (declaration.property == "display" && declaration.value.lowercased() != "none")
                    || (declaration.property == "visibility" && declaration.value.lowercased() == "visible")
            }
        }
    }

    struct Page {
        var markup: String
        var lower: String
        var blocks: [Block]
        var selectors: String
        var code: String
        var svgTargets: Set<String>
        var declarations: [(block: Block, property: String, value: String)]
    }

    /// Design issues of a web app's page; none for a layout app.
    public static func issues(in manifest: MiniAppManifest) -> [Issue] {
        manifest.web.map { issues(inPage: $0.html) } ?? []
    }

    /// Errors first, at most one issue per rule, in the order of `rules`.
    public static func issues(inPage html: String) -> [Issue] {
        let markup = withoutDelimited(Array(html.utf16), open: "<!--", close: "-->")
        let blocks = cssBlocks(withoutElements(markup, tag: "svg"))
        let page = Page(markup: string(markup[...]), lower: string(asciiLower(markup)[...]), blocks: blocks,
                        selectors: blocks.map(\.selector).joined(separator: "\n"),
                        code: string(withoutScriptComments(Array(bodies(markup, tag: "script").joined(separator: [10])))[...]),
                        svgTargets: svgTargets(markup),
                        declarations: blocks.flatMap { block in block.declarations.map { (block, $0.property, $0.value) } })
        return rules.compactMap { rule, severity, check in
            check(page).map { Issue(severity: severity, rule: rule, path: "web.html", message: $0) }
        }
    }

    static let rules: [(String, Severity, @Sendable (Page) -> String?)] = [
        ("tiny-text", .error, { tinyText($0, counts: certainText($0)) }),
        ("hover-only", .warning, hoverOnly),
        ("fixed-width", .warning, fixedWidth),
        ("tiny-text", .warning, { page in tinyText(page, counts: certainText(page)) == nil ? tinyText(page, counts: { _ in true }) : nil }),
        ("viewport", .warning, ownViewport),
        ("font-family", .warning, fontFamilies),
        ("colors", .warning, hardCodedColors),
        ("website-chrome", .warning, websiteChrome),
        ("hover-states", .warning, hoverStates),
        ("hover-events", .warning, hoverEvents),
        ("wide-width", .warning, wideWidth),
        ("locale", .warning, fixedLocale),
        ("sample-data", .warning, sampleData),
        ("external-fetch", .warning, externalFetch),
    ]

    static let number = #"(\d+(?:\.\d+)?|\.\d+)"#
    static let pxValue = "(?i)^\(number)(px|pt)$"
    static let sizeToken = "(?i)^\(number)(px|pt|em|rem|%|vw|vh)(?:/\\S*)?$"

    static let hoverMedia = #"\(\s*(?:any-)?hover\s*:\s*hover\s*\)|\(\s*(?:any-)?pointer\s*:\s*fine\s*\)"#

    /// An `@media` or `@container` prelude.
    static func isConditional(_ prelude: String) -> Bool {
        ["@media", "@container"].contains { name in
            prelude.hasPrefix(name) && prelude.dropFirst(name.count).first.map { !$0.isLetter && !$0.isNumber && $0 != "_" } != false
        }
    }

    static func selectorList(_ selector: String) -> [String] {
        selector.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    static func lastCompound(_ selector: String) -> String {
        selector.split(whereSeparator: { $0.isWhitespace || $0 == ">" || $0 == "+" || $0 == "~" }).last.map(String.init) ?? ""
    }

    static func classes(_ selector: String) -> [String] {
        matches(#"\.([\w-]+)"#, in: selector).map { $0[1] }
    }

    /// Classes (".x"), ids ("#x") and tag names of the elements inside each <svg>, which scale with its viewBox.
    static func svgTargets(_ markup: Text) -> Set<String> {
        let lower = asciiLower(markup)
        var targets: Set<String> = ["svg", "text", "tspan"]
        for element in elements(lower, tag: "svg") {
            for tag in matches(#"<([a-z][\w-]*)([^<>]*)>"#, in: string(lower[element.start..<element.end])) {
                targets.insert(tag[1])
                for attribute in matches(#"\b(class|id)\s*=\s*(?:["']([^"']*)["']|([^\s"'<>]+))"#, in: tag[2]) {
                    for name in (attribute[2] + attribute[3]).split(whereSeparator: \.isWhitespace) {
                        targets.insert((attribute[1] == "class" ? "." : "#") + name)
                    }
                }
            }
        }
        return targets
    }

    static func targetsSvg(_ selector: String, _ targets: Set<String>) -> Bool {
        let names = matches(#"([.#][\w-]+)"#, in: selector).map { $0[1] }
            + matches(#"(?:^|[\s>+~,(])([a-z][\w-]*)"#, in: selector).map { $0[1] }
        return names.contains(where: targets.contains)
    }

    static func hoverOnly(_ page: Page) -> String? {
        guard !contains(":(?:focus|active)", page.selectors) else { return nil }
        let revealing = page.blocks.filter(\.reveals)
        var otherReveals: [String: (state: Bool, classes: Set<String>)] = [:]
        for selector in revealing.flatMap({ selectorList($0.selector) }) where !selector.contains(":hover") {
            var known = otherReveals[lastCompound(selector), default: (false, [])]
            known.state = known.state || contains(#":(?:focus|active|checked|target)|\["#, selector)
            known.classes.formUnion(classes(selector))
            otherReveals[lastCompound(selector)] = known
        }
        for block in revealing where !contains(hoverMedia, block.atRules) {
            for selector in selectorList(block.selector) where selector.contains(":hover") {
                let base = selector.replacingOccurrences(of: ":hover", with: "")
                let baseClasses = Set(classes(base))
                if let other = otherReveals[lastCompound(base)], other.state || !other.classes.isSubset(of: baseClasses) { continue }
                return "\"\(selector)\" shows content only on hover, which a phone never has; also show it on :focus-within or with a tap"
            }
        }
        return nil
    }

    /// The first width over the phone's that no max-width in the same rule caps.
    static func wideFixedWidth(_ page: Page) -> String? {
        for block in page.blocks {
            let capped = block.declarations.contains { $0.property == "max-width" || $0.property == "max-inline-size" }
            if block.conditional || capped { continue }
            for declaration in block.declarations where declaration.property == "width" || declaration.property == "inline-size" {
                if let size = matches(pxValue, in: declaration.value).first, px(size[1], size[2]) > phoneWidth {
                    return "\(declaration.property): \(declaration.value)"
                }
            }
        }
        return nil
    }

    static func hasScroller(_ page: Page) -> Bool {
        page.declarations.contains { _, property, value in
            ["overflow", "overflow-x", "overflow-inline"].contains(property) && contains(#"(?i)\b(?:auto|scroll|hidden)\b"#, value)
        }
    }

    static func fixedWidth(_ page: Page) -> String? {
        guard let width = wideFixedWidth(page), !hasScroller(page) else { return nil }
        return "\(width) is wider than the phone (\(Int(phoneWidth)) pt); add max-width: 100% or use a percentage"
    }

    static func wideWidth(_ page: Page) -> String? {
        if hasScroller(page), let width = wideFixedWidth(page) {
            return "\(width) is wider than the phone (\(Int(phoneWidth)) pt); fine inside a horizontal scroller, otherwise add max-width: 100%"
        }
        for (block, property, value) in page.declarations
        where !block.conditional && (property == "min-width" || property == "min-inline-size") {
            if let size = matches(pxValue, in: value).first, px(size[1], size[2]) > phoneWidth {
                return "\(property): \(value) is wider than the phone (\(Int(phoneWidth)) pt); fine inside a horizontal scroller, otherwise drop it"
            }
        }
        return nil
    }

    /// Print styles, visually hidden text and SVG text, which scales with its viewBox.
    static func isExempt(_ block: Block, _ svgTargets: Set<String>) -> Bool {
        contains(#"\bprint\b"#, block.atRules) || contains("sr-only|visually-hidden|screen-reader", block.selector)
            || targetsSvg(block.selector, svgTargets)
    }

    /// Tiny text is certain only in a top-level rule outside html/:root (a rem base), on a page without SVG, which may scale it.
    static func certainText(_ page: Page) -> @Sendable (Block) -> Bool {
        let svg = page.lower.contains("<svg") || page.code.contains("createElementNS")
        return { block in !svg && block.atRules.isEmpty && !selectorList(block.selector).contains { $0 == "html" || $0 == ":root" } }
    }

    static func tinyText(_ page: Page, counts: (Block) -> Bool) -> String? {
        for block in page.blocks where counts(block) {
            let hidden = block.declarations.contains { declaration in
                declaration.property == "clip" || declaration.property == "clip-path"
                    || (declaration.property == "position" && contains("(?i)^(?:absolute|fixed)$", declaration.value))
                    || (declaration.property == "opacity" && contains(#"^0(?:\.0*)?$"#, declaration.value))
            }
            for declaration in block.declarations {
                let size: [String]? = switch declaration.property {
                case "font-size": matches(pxValue, in: declaration.value).first
                case "font": fontShorthand(declaration.value)?.size
                default: nil
                }
                guard let size, contains("(?i)^p[xt]$", size[2]) else { continue }
                let pixels = px(size[1], size[2])
                if pixels > 0, pixels < minTextPx, !(hidden && pixels <= hiddenTextPx), !isExempt(block, page.svgTargets) {
                    return "text at \(size[1])\(size[2]) is unreadable on the phone; use at least \(Int(minTextPx)) px, better the inherited size"
                }
            }
        }
        return nil
    }

    static func ownViewport(_ page: Page) -> String? {
        guard contains(#"(?i)<meta\b[^<>]*name\s*=\s*["']?viewport"#, page.markup) else { return nil }
        return "Orbit sets the viewport and replaces this <meta name=\"viewport\">; leave it out"
    }

    static func fontFamilies(_ page: Page) -> String? {
        var foreign: [String] = []
        var seen: Set<String> = []
        for (_, property, value) in page.declarations {
            let stack: String? = switch property {
            case "font-family": value
            case "font": fontShorthand(value)?.families
            default: nil
            }
            guard let stack, !contains(#"(?i)var\("#, stack) else { continue }
            for family in stack.split(separator: ",", omittingEmptySubsequences: false) {
                let name = replacing(#"^["']|["']$"#, in: family.trimmingCharacters(in: .whitespacesAndNewlines), with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty, !systemFamilies.contains(name.lowercased()), seen.insert(name).inserted { foreign.append(name) }
            }
        }
        guard !foreign.isEmpty else { return nil }
        let names = foreign.prefix(3).map { "\"\($0)\"" }.joined(separator: ", ")
        return "font-family \(names) is not the system font; inherit Orbit's font (-apple-system / system-ui)"
    }

    static func hardCodedColors(_ page: Page) -> String? {
        var colors: Set<String> = []
        for (_, _, value) in page.declarations {
            for match in matches(#"(?i)#(?:[0-9a-f]{8}|[0-9a-f]{6}|[0-9a-f]{3,4})\b|(?:rgb|hsl)a?\([^()]*\)"#, in: withoutVar(value)) {
                colors.insert(replacing(#"\s+"#, in: match[0].lowercased(), with: ""))
            }
        }
        guard colors.count >= manyColors else { return nil }
        return "\(colors.count) hard-coded colors; use var(--orbit-text), var(--orbit-secondary), var(--orbit-tint) and the other theme colors so light and dark mode work"
    }

    static func websiteChrome(_ page: Page) -> String? {
        let lower = page.lower
        var parts: [String] = []
        if bodies(Array(lower.utf16), tag: "header").contains(where: { contains(#"<img\b|<svg\b|logo"#, string($0[...])) }) {
            parts.append("a logo header")
        }
        if contains(#"<nav\b"#, lower) { parts.append("<nav>") }
        if contains(#"<footer\b"#, lower) { parts.append("<footer>") }
        guard !parts.isEmpty else { return nil }
        return "website chrome (\(parts.joined(separator: ", "))); an app screen starts with its content, Orbit shows the title and navigation"
    }

    static func hoverStates(_ page: Page) -> String? {
        guard page.selectors.contains(":hover"), !page.selectors.contains(":active") else { return nil }
        return ":hover without :active; a tap never hovers, give buttons and rows a pressed state with :active"
    }

    static func hoverEvents(_ page: Page) -> String? {
        let lower = page.lower
        let hover = contains(#"addEventListener\(\s*["'`]mouse(?:over|enter)["'`]|\.onmouse(?:over|enter)\s*="#, page.code)
            || contains(#"\sonmouse(?:over|enter)\s*="#, lower)
        let tap = contains(#"addEventListener\(\s*["'`](?:click|pointer\w*|touch\w*)["'`]|\.on(?:click|pointer\w+|touch\w+)\s*=|\.on\(\s*["'`]click|\.click\("#, page.code)
            || contains(#"\son(?:click|pointer\w+|touch\w+)\s*="#, lower)
        guard hover, !tap else { return nil }
        return "listens to mouseover/mouseenter but not to taps; a phone has no hover, also handle click"
    }

    static func fixedLocale(_ page: Page) -> String? {
        let pattern = #"(?:toLocale(?:Date|Time)?String|Intl\.\w+)\s*\(\s*(["'`])([A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*)\1"#
        guard let match = matches(pattern, in: page.code).first else { return nil }
        return "formats with the fixed locale \"\(match[2])\"; pass undefined so dates and numbers follow the device region"
    }

    static func sampleData(_ page: Page) -> String? {
        guard !contains(#"orbit\s*\.\s*(?:data|executor)\b"#, page.code) else { return nil }
        let records = mostRecords(Array(page.code.utf16))
        let recordLike = contains(#"\b(?:name|title|date|amount|price|time|start|end|due|total|category)["']?\s*:|\d{4}-\d{2}-\d{2}"#, page.code)
        guard records >= manyRecords, recordLike else { return nil }
        return "\(records) hard-coded records and no orbit.data or orbit.executor call; real data comes from orbit.data (iOS sources) or orbit.executor (connected services)"
    }

    static func externalFetch(_ page: Page) -> String? {
        guard let match = matches(#"\bfetch\s*\(\s*["'`](https://[^/"'`$]+)"#, in: page.code).first else { return nil }
        return "fetches \(match[1]); for data prefer orbit.data (iOS sources) or orbit.executor (connected services)"
    }

    /// The size (match groups) and families of a `font` shorthand, nil for a system keyword such as -apple-system-body.
    static func fontShorthand(_ value: String) -> (size: [String], families: String)? {
        let tokens = value.split(whereSeparator: \.isWhitespace).map(String.init)
        for (index, token) in tokens.enumerated() {
            guard let size = matches(sizeToken, in: token).first else { continue }
            var families = index + 1
            if token.hasSuffix("/") {
                families += 1
            } else if families < tokens.count, tokens[families] == "/" {
                families += 2
            } else if families < tokens.count, tokens[families].hasPrefix("/") {
                families += 1
            }
            return (size, tokens.dropFirst(families).joined(separator: " "))
        }
        return nil
    }

    static func px(_ value: String, _ unit: String) -> Double {
        (Double(value) ?? 0) * (unit.lowercased() == "pt" ? 4.0 / 3.0 : 1)
    }

    typealias Text = [UInt16]

    static func unit(_ scalar: Unicode.Scalar) -> UInt16 {
        UInt16(scalar.value)
    }

    static func string(_ text: ArraySlice<UInt16>) -> String {
        String(decoding: text, as: UTF16.self)
    }

    /// Lowercases A-Z only, so offsets stay the same as in the original text.
    static func asciiLower(_ text: String) -> String {
        String(decoding: asciiLower(Array(text.utf16)), as: UTF16.self)
    }

    static func asciiLower(_ text: Text) -> Text {
        text.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 }
    }

    static func find(_ needle: String, in text: Text, from start: Int) -> Int? {
        let needle = Array(needle.utf16)
        guard start >= 0, !needle.isEmpty, text.count >= needle.count else { return nil }
        var index = start
        while index <= text.count - needle.count {
            if text[index] == needle[0], text[index..<index + needle.count].elementsEqual(needle) { return index }
            index += 1
        }
        return nil
    }

    static func isQuote(_ char: UInt16, backtick: Bool = false) -> Bool {
        char == unit("\"") || char == unit("'") || (backtick && char == unit("`"))
    }

    /// Index just past the quoted string that starts at `start`; the end if it is unclosed.
    static func stringEnd(_ text: Text, from start: Int) -> Int {
        var index = start + 1
        while index < text.count {
            if text[index] == unit("\\") {
                index += 1
            } else if text[index] == text[start] {
                return index + 1
            }
            index += 1
        }
        return text.count
    }

    /// The text without each part from `open` to `close`; an unclosed one runs to the end.
    static func withoutDelimited(_ text: Text, open: String, close: String) -> Text {
        var result: Text = []
        var from = 0
        while let start = find(open, in: text, from: from) {
            result += text[from..<start]
            guard let end = find(close, in: text, from: start + open.utf16.count) else { return result }
            from = end + close.utf16.count
        }
        return result + text[from...]
    }

    /// Each `<tag …>…</tag>` as (start, bodyStart, bodyEnd, end); stops at the first one that is not closed.
    static func elements(_ lower: Text, tag: String) -> [(start: Int, bodyStart: Int, bodyEnd: Int, end: Int)] {
        var found: [(Int, Int, Int, Int)] = []
        var from = 0
        let length = tag.utf16.count
        let separators: Set<UInt16> = [32, 9, 10, 11, 12, 13, unit("/"), unit(">")]
        while let open = find("<\(tag)", in: lower, from: from) {
            from = open + 1
            if open + length + 1 < lower.count, !separators.contains(lower[open + length + 1]) { continue }
            guard let bodyStart = find(">", in: lower, from: open), let close = find("</\(tag)", in: lower, from: bodyStart) else { break }
            let end = find(">", in: lower, from: close).map { $0 + 1 } ?? lower.count
            found.append((open, bodyStart + 1, close, end))
            from = end
        }
        return found
    }

    static func bodies(_ html: Text, tag: String) -> [Text] {
        elements(asciiLower(html), tag: tag).map { Array(html[$0.bodyStart..<$0.bodyEnd]) }
    }

    static func withoutElements(_ html: Text, tag: String) -> Text {
        var result: Text = []
        var from = 0
        for element in elements(asciiLower(html), tag: tag) {
            result += html[from..<element.start]
            from = element.end
        }
        return result + html[from...]
    }

    /// Each <style> body; one with a media attribute other than all or screen is wrapped in that @media rule.
    static func styleSheets(_ html: Text) -> [Text] {
        let lower = asciiLower(html)
        return elements(lower, tag: "style").map { element in
            let media = (matches(#"\smedia\s*=\s*["']?([^"'<>]*)"#, in: string(lower[element.start..<element.bodyStart])).first?[1] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let body = Array(html[element.bodyStart..<element.bodyEnd])
            return media.isEmpty || media == "all" || media == "screen" ? body : Array("@media \(media){".utf16) + body + [unit("}")]
        }
    }

    /// Style sheets and style attributes as rule blocks; an attribute is a block with an empty selector.
    static func cssBlocks(_ html: Text) -> [Block] {
        let attributes = matches(#"(?i)\sstyle\s*=\s*(?:"([^"]*)"|'([^']*)')"#, in: string(html[...]))
            .map { Array("{\($0[1].isEmpty ? $0[2] : $0[1])}".utf16) }
        let css = withoutDelimited(Array((styleSheets(html) + attributes).joined(separator: [10])), open: "/*", close: "*/")
        var blocks: [Block] = []
        var open: [Block] = []
        func declare(_ text: ArraySlice<UInt16>) {
            guard !open.isEmpty, let colon = text.firstIndex(of: unit(":")) else { return }
            var value = string(text[(colon + 1)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if asciiLower(value).hasSuffix("!important") {
                value = String(value.dropLast("!important".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let property = string(text[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            open[open.count - 1].declarations.append(Declaration(property: property, value: value))
        }
        var start = 0
        var parens = 0
        var index = 0
        while index < css.count {
            let char = css[index]
            if isQuote(char) {
                index = stringEnd(css, from: index) - 1
            } else if char == unit("(") {
                parens += 1
            } else if char == unit(")") {
                parens = max(0, parens - 1)
            } else if parens == 0, char == unit(";") {
                declare(css[start..<index])
                start = index + 1
            } else if parens == 0, char == unit("{") {
                let selector = asciiLower(string(css[start..<index]).trimmingCharacters(in: .whitespacesAndNewlines))
                let atRules = (open.last?.atRules ?? "") + (selector.hasPrefix("@") ? selector + "\n" : "")
                open.append(Block(selector: selector, atRules: atRules,
                                  conditional: (open.last?.conditional ?? false) || isConditional(selector)))
                start = index + 1
            } else if parens == 0, char == unit("}") {
                declare(css[start..<index])
                if let block = open.popLast() { blocks.append(block) }
                start = index + 1
            }
            index += 1
        }
        return blocks + open.reversed()
    }

    /// Script text without `//` and block comments; strings stay.
    static func withoutScriptComments(_ script: Text) -> Text {
        var result: Text = []
        var from = 0
        var index = 0
        while index < script.count {
            let char = script[index]
            if isQuote(char, backtick: true) {
                index = stringEnd(script, from: index) - 1
            } else if char == unit("/"), index + 1 < script.count, script[index + 1] == unit("/") || script[index + 1] == unit("*") {
                result += script[from..<index]
                let line = script[index + 1] == unit("/")
                let close = find(line ? "\n" : "*/", in: script, from: index + 2)
                from = close.map { line ? $0 : $0 + 2 } ?? script.count
                index = from - 1
            }
            index += 1
        }
        return result + script[from...]
    }

    /// The text without each `var(…)`, fallbacks included.
    static func withoutVar(_ value: String) -> String {
        let text = Array(value.utf16)
        let lower = Array(asciiLower(value).utf16)
        var result: Text = []
        var from = 0
        while let at = find("var(", in: lower, from: from) {
            result += text[from..<at]
            var depth = 0
            var index = at + 3
            while index < text.count {
                let char = text[index]
                if isQuote(char) {
                    index = stringEnd(text, from: index) - 1
                } else if char == unit("(") {
                    depth += 1
                } else if char == unit(")") {
                    depth -= 1
                    if depth == 0 { break }
                }
                index += 1
            }
            from = min(text.count, index + 1)
        }
        return string((result + text[from...])[...])
    }

    /// The most `{` items directly inside one `[…]` literal.
    static func mostRecords(_ code: Text) -> Int {
        var stack: [(char: UInt16, records: Int)] = []
        var most = 0
        var index = 0
        while index < code.count {
            let char = code[index]
            if isQuote(char, backtick: true) {
                index = stringEnd(code, from: index) - 1
            } else if char == unit("(") || char == unit("[") || char == unit("{") {
                if char == unit("{"), stack.last?.char == unit("[") { stack[stack.count - 1].records += 1 }
                stack.append((char, 0))
            } else if char == unit(")") || char == unit("]") || char == unit("}") {
                if let closed = stack.popLast(), closed.char == unit("[") { most = max(most, closed.records) }
            }
            index += 1
        }
        return most
    }

    final class Expressions: @unchecked Sendable {
        private let lock = NSLock()
        private var compiled: [String: NSRegularExpression] = [:]

        func callAsFunction(_ pattern: String) -> NSRegularExpression {
            lock.withLock {
                if let expression = compiled[pattern] { return expression }
                let expression = try! NSRegularExpression(pattern: pattern)
                compiled[pattern] = expression
                return expression
            }
        }
    }

    /// Compiled once per pattern: the rules match many short values.
    static let regex = Expressions()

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
