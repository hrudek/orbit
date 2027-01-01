import Foundation

/// A foreign text the user is asked about, written so that nothing in it is hidden: only characters known to be visible
/// are shown as they are, and gaps, line ends and all others are named.
struct LegibleText: Equatable {
    /// The whole text. A long line continues on the next row; "⏎" ends one.
    private(set) var rows: [String] = []
    private(set) var lines = 0
    /// Per row, how many lines end before it.
    private var linesBefore: [Int] = []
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
        var index = 0
        // How many marks the last letter can still take.
        var marks = 0, isLatin = false
        while index < scalars.count {
            let scalar = scalars[index]
            if Self.isBlank(scalar) {
                index = addBlanks(scalars, from: index)
                marks = 0
                continue
            }
            let kind = Self.kind(of: scalar)
            if kind == .shown || kind == .letter || (kind == .mark && marks > 0 && (!isLatin || Self.latinMarks.contains(scalar.value))) {
                add(String(scalar))
                if kind == .letter { isLatin = Self.latin.contains { $0.contains(scalar.value) } }
                marks = kind == .letter ? 2 : kind == .mark ? marks - 1 : 0
                index += 1
                continue
            }
            let run = scalars[index...].prefix { $0 == scalar }.count
            if let sign = Self.signs[scalar] {
                for _ in 0..<run { add(String(sign)) }
            } else {
                add(Self.name(scalar, run))
            }
            marks = 0
            index += run
        }
        if width > 0 { endRow() }
        if isInLine { lines += 1 }
    }

    /// A row for the screen. Hebrew and Arabic letters would turn the order of what stands around them, so every
    /// character goes to the right of the one before it.
    static func leftToRight(_ row: String) -> String { "\u{200e}\u{202d}" + row }

    /// How many lines are not shown to their end when `row` is the last one on the screen.
    func linesBelow(_ row: Int) -> Int { row + 1 < rows.count ? lines - linesBefore[row + 1] : 0 }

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
        linesBefore.append(lines)
        row = ""
        width = 0
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\n" || scalar == "\r" }

    private enum Kind { case shown, letter, mark, named }

    /// Scripts and signs the iPhone has glyphs for. A test on Apple's side checks that each one leaves ink.
    private static let readable: [ClosedRange<UInt32>] = [
        0x21...0x7E, 0xA1...0xAC, 0xAE...0x52F, 0x531...0x5F4, 0x606...0x6FF, 0x750...0x77F, 0x900...0xDFF, 0xE01...0xE5B,
        0x10A0...0x10FF, 0x1E00...0x1FFF, 0x2010...0x2027, 0x2030...0x205E, 0x2070...0x209C, 0x20A0...0x20C0,
        0x2100...0x23FF, 0x2460...0x27FF, 0x2900...0x2BFF, 0x3001...0x303E, 0x3041...0x312F, 0x3131...0x318E,
        0x3200...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7A3, 0xFF01...0xFF60, 0xFFE0...0xFFE6,
        0x1F100...0x1F64F, 0x1F680...0x1F6FF, 0x1F900...0x1F9FF, 0x1FA70...0x1FAFF,
    ]

    /// What this type writes itself, blank or cut-off letters, and marks that reach over the next letter.
    private static let unclear: Set<Unicode.Scalar> = ["⏎", "⟨", "⟩", "⇥", "⌫", "⎋", "\u{674}", "\u{d4e}", "\u{35c}", "\u{35d}",
                                                       "\u{35e}", "\u{35f}", "\u{360}", "\u{361}", "\u{362}"]
    private static let latin: [ClosedRange<UInt32>] = [0x41...0x5A, 0x61...0x7A, 0xAA...0x2AF, 0x1E00...0x1EFF, 0xFF21...0xFF5A]
    private static let latinMarks: ClosedRange<UInt32> = 0x300...0x36F

    private static func kind(of scalar: Unicode.Scalar) -> Kind {
        if unclear.contains(scalar) { return .named }
        if (0x21...0x7E).contains(scalar.value) { return scalar.properties.isAlphabetic ? .letter : .shown }
        guard readable.contains(where: { $0.contains(scalar.value) }), !scalar.properties.isDefaultIgnorableCodePoint else { return .named }
        return switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: .letter
        // One that strikes the letter out may make another of it.
        case .nonspacingMark, .spacingMark: scalar.properties.canonicalCombiningClass == .overlay ? .named : .mark
        case .decimalNumber, .letterNumber, .otherNumber, .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: .shown
        default: .named
        }
    }

    private static func name(_ scalar: Unicode.Scalar, _ count: Int) -> String {
        let code = String(scalar.value, radix: 16, uppercase: true)
        return "⟨U+\(String(repeating: "0", count: max(0, 4 - code.count)))\(code)\(count > 1 ? " × \(count.formatted())" : "")⟩"
    }
}
