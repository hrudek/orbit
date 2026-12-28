import Foundation

/// A foreign text the user is asked about, written so that nothing in it is hidden: gaps, line ends, and characters
/// that take no room or reorder others are named.
struct LegibleText: Equatable {
    /// The whole text. A long line continues on the next row; "⏎" ends one.
    private(set) var rows: [String] = []
    private(set) var lines = 0
    let characters: Int

    private static let rowLength = 400
    private static let longestGap = 16
    private static let signs: [Unicode.Scalar: Character] = ["\t": "⇥", "\u{7f}": "⌫", "\u{1b}": "⎋"]

    private var row = ""
    private var width = 0
    private var isInLine = false

    init(_ text: String) {
        let scalars = Array(text.unicodeScalars)
        // Not `text.count`, which takes any number of joiners for one character.
        characters = scalars.count
        var index = 0, marks = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if Self.isBlank(scalar) {
                marks = 0
                index = addBlanks(scalars, from: index)
                continue
            }
            let run = scalars[index...].prefix { $0 == scalar }.count
            if let sign = Self.signs[scalar] {
                for _ in 0..<run { add(String(sign)) }
            } else if Self.isHidden(scalar) {
                add(Self.name(scalar, run))
            } else if Self.isMark(scalar) {
                // Many marks on one letter cover the text around it.
                let shown = min(run, max(0, 2 - marks))
                for _ in 0..<shown { add(String(scalar)) }
                if run > shown { add(Self.name(scalar, run - shown)) }
                marks += run
                index += run
                continue
            } else {
                for _ in 0..<run { add(String(scalar)) }
            }
            marks = 0
            index += run
        }
        if width > 0 { endRow() }
        if isInLine { lines += 1 }
    }

    var summary: String {
        "\(lines.formatted()) \(lines == 1 ? "line" : "lines"), \(characters.formatted()) \(characters == 1 ? "character" : "characters")"
    }

    /// Spaces and line ends from `start` on; gives where they stop.
    private mutating func addBlanks(_ scalars: [Unicode.Scalar], from start: Int) -> Int {
        let end = scalars[start...].firstIndex { !Self.isBlank($0) } ?? scalars.count
        var breaks = 0, lastBreak = start, index = start
        while index < end {
            if scalars[index] != " " {
                if scalars[index] == "\r", index + 1 < end, scalars[index + 1] == "\n" { index += 1 }
                breaks += 1
                lastBreak = index + 1
            }
            index += 1
        }
        index = start
        if breaks > 3 {
            let spaces = scalars[start...].prefix { $0 == " " }.count
            addSpaces(spaces)
            endLine()
            add("⟨\((breaks - 1).formatted()) empty lines⟩")
            endRow()
            lines += breaks - 1
            isInLine = false
            index = lastBreak
        }
        while index < end {
            if scalars[index] == " " {
                let spaces = scalars[index..<end].prefix { $0 == " " }.count
                addSpaces(spaces)
                index += spaces
            } else {
                if scalars[index] == "\r", index + 1 < end, scalars[index + 1] == "\n" { index += 1 }
                endLine()
                index += 1
            }
        }
        return end
    }

    private mutating func addSpaces(_ count: Int) {
        add(count > Self.longestGap ? "⟨\(count.formatted()) spaces⟩" : String(repeating: " ", count: count))
    }

    private mutating func add(_ text: String) {
        row.unicodeScalars += text.unicodeScalars
        width += text.unicodeScalars.count
        if !text.isEmpty { isInLine = true }
        if width >= Self.rowLength { endRow() }
    }

    private mutating func endLine() {
        add("⏎")
        if width > 0 { endRow() }
        lines += 1
        isInLine = false
    }

    private mutating func endRow() {
        rows.append(row)
        row = ""
        width = 0
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\n" || scalar == "\r" }

    private static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        [.nonspacingMark, .enclosingMark].contains(scalar.properties.generalCategory)
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isDefaultIgnorableCodePoint { return true }
        // The empty Braille pattern counts as a symbol.
        if scalar == "\u{2800}" { return true }
        return switch scalar.properties.generalCategory {
        case .control, .format, .spaceSeparator, .lineSeparator, .paragraphSeparator, .unassigned, .privateUse, .surrogate: true
        default: false
        }
    }

    private static func name(_ scalar: Unicode.Scalar, _ count: Int) -> String {
        let code = String(scalar.value, radix: 16, uppercase: true)
        return "⟨U+\(String(repeating: "0", count: max(0, 4 - code.count)))\(code)\(count > 1 ? " × \(count.formatted())" : "")⟩"
    }
}
