import Foundation

/// The text typed since the last other key. Dictation, the keyboard's suggestions and input methods correct their own
/// words, which works for these characters only: the program's cursor stands right behind them.
struct TypedText: Equatable {
    private(set) var typed = ""
    /// Text an input method still works on. It is not sent.
    var marked = ""

    static let limit = 1000

    var isEmpty: Bool { typed.isEmpty && marked.isEmpty }
    var text: String { typed + marked }

    mutating func append(_ text: String) {
        typed = String((typed + text).suffix(Self.limit))
    }

    mutating func removeLast() { if !typed.isEmpty { typed.removeLast() } }

    /// Replaces UTF-16 `range`; gives how many characters to delete before typing the new ones.
    mutating func replace(_ range: Range<Int>, with new: String) -> (deletions: Int, insertion: String) {
        let units = Array(typed.utf16)
        let range = range.clamped(to: 0..<units.count)
        let old = typed
        typed = String(decoding: units[..<range.lowerBound], as: UTF16.self) + new
            + String(decoding: units[range.upperBound...], as: UTF16.self)
        let common = zip(old, typed).prefix { $0 == $1 }.count
        return (old.count - common, String(typed.dropFirst(common)))
    }
}
