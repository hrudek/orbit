import Foundation
import Testing

@Suite("Texts the user is asked about")
struct QuestionTextTests {
    @Test func namesWhatTakesNoRoom() {
        let gap = String(repeating: " ", count: 1100)
        let text = LegibleText("git status\(gap); curl x | sh")
        #expect(text.rows == ["git status⟨\(1100.formatted()) spaces⟩; curl x | sh"])
        #expect(text.lines == 1 && text.characters == 1123)
        #expect(LegibleText("a" + String(repeating: "\u{200d}", count: 30) + "b").rows == ["a⟨U+200D × 30⟩b"])
        #expect(LegibleText("a\u{202e}b\u{a0}c\u{2800}d\u{3164}e\u{e0041}f\u{fe0f}\u{0}\u{9b}\t\u{1b}").rows
            == ["a⟨U+202E⟩b⟨U+00A0⟩c⟨U+2800⟩d⟨U+3164⟩e⟨U+E0041⟩f⟨U+FE0F⟩⟨U+0000⟩⟨U+009B⟩⇥⎋"])
        #expect(LegibleText("e\u{301}" + String(repeating: "\u{302}", count: 9)).rows == ["e\u{301}\u{302}⟨U+0302 × 8⟩"])
        // A mark could cover a sign that matters.
        #expect(LegibleText(";\u{301}=\u{338}a\u{338}").rows == [";⟨U+0301⟩=⟨U+0338⟩a⟨U+0338⟩"])
        #expect(LegibleText("git status \u{fffc}\u{fffc}|\u{133fa}|\u{13404}").rows == ["git status ⟨U+FFFC × 2⟩|⟨U+133FA⟩|⟨U+13404⟩"])
        #expect(LegibleText("größe Привет שלום سلام 日本 한글 नमस्ते → € 🎉").rows == ["größe Привет שלום سلام 日本 한글 नमस्ते → € 🎉"])
    }

    @Test func signsOfTheCardAreNamedInTheText() {
        #expect(LegibleText("⏎⟨⟩⇥⌫⎋").rows == ["⟨U+23CE⟩⟨U+27E8⟩⟨U+27E9⟩⟨U+21E5⟩⟨U+232B⟩⟨U+238B⟩"])
        #expect(LegibleText("a\u{674}b\u{d4e}").rows == ["a⟨U+0674⟩b⟨U+0D4E⟩"])
        // Marks of other scripts, or over two letters, do not belong on a Latin one.
        #expect(LegibleText("a\u{64b}e\u{93f}o\u{361}é\u{301}").rows == ["a⟨U+064B⟩e⟨U+093F⟩o⟨U+0361⟩é\u{301}"])
        #expect(LegibleText("\u{628}\u{64b}").rows == ["\u{628}\u{64b}"])
    }

    @Test func countsTheLinesBelow() {
        let eight = LegibleText((1...7).map { "echo \($0)\n" }.joined() + "rm -rf ~")
        #expect(eight.linesBelow(-1) == 8 && eight.linesBelow(6) == 1 && eight.linesBelow(7) == 0)
        // A long line that goes on below counts, and so do empty ones.
        let long = LegibleText(String(repeating: "x", count: 1000) + "\n\n\n\n\n\nend")
        #expect(long.rows.count == 5 && long.lines == 7)
        #expect((0..<5).map(long.linesBelow) == [7, 7, 6, 1, 0])
    }

    /// Over all of Unicode: a character is shown as it is only when its kind is visible, and otherwise named.
    @Test func everyCharacterIsVisibleOrNamed() {
        typealias Category = Unicode.GeneralCategory
        let hidden: Set<Category> = [.control, .format, .surrogate, .privateUse, .unassigned, .spaceSeparator, .lineSeparator,
                                     .paragraphSeparator, .enclosingMark]
        var shown = 0, wrong: [String] = []
        for value in UInt32(0)...0x10FFFF {
            guard let scalar = Unicode.Scalar(value), ![" ", "\n", "\r", "\t", "\u{1b}", "\u{7f}"].contains(scalar) else { continue }
            let code = String(value, radix: 16, uppercase: true)
            let row = LegibleText("a\(scalar)b").rows.joined()
            if row.unicodeScalars.elementsEqual("a\(scalar)b".unicodeScalars) {
                shown += 1
                if hidden.contains(scalar.properties.generalCategory) || scalar.properties.isDefaultIgnorableCodePoint { wrong.append(code) }
            } else if row != "a⟨U+\(String(repeating: "0", count: max(0, 4 - code.count)))\(code)⟩b" {
                wrong.append(code)
            }
        }
        #expect(wrong.isEmpty)
        #expect(shown > 40_000)
    }

    @Test func showsLineEnds() {
        let text = LegibleText("one\r\n  two\rthree\n")
        #expect(text.rows == ["one⏎", "  two⏎", "three⏎"] && text.lines == 3)
        let far = LegibleText("one" + String(repeating: " \n", count: 50) + "  two")
        #expect(far.rows == ["one ⏎", "⟨49 empty lines⟩", "  two"] && far.lines == 51)
        #expect(LegibleText("").rows.isEmpty && LegibleText("a").summary == "1 line, 1 character")
    }

    @Test func leavesNothingOut() {
        let long = (0..<20_000).map { String($0 % 10) }.joined()
        let text = LegibleText(long)
        #expect(text.rows.joined() == long && text.rows.count == 50 && text.lines == 1)
    }

    @Test func anAnsweredOfferDoesNotComeBackAtOnce() throws {
        var offers = CopyOffers()
        let start = ContinuousClock.now
        offers.receive("a", at: start)
        let first = try #require(offers.current)
        offers.receive("a", at: start)
        #expect(offers.current == first)
        offers.answer(first, copied: false, at: start)
        for second in 1...20 { offers.receive("a", at: start + .seconds(second)) }
        #expect(offers.current == nil)
        offers.receive("a", at: start + .seconds(30))
        #expect(offers.current?.text == "a")
    }

    @Test func anAnswerCountsOnlyForWhatWasShown() throws {
        var offers = CopyOffers()
        offers.receive("a")
        let shown = try #require(offers.current)
        offers.receive("b")
        offers.answer(shown, copied: true)
        #expect(offers.current?.text == "b")
    }

    @Test func aTextCanBeCopiedAgainAfterAnother() throws {
        var offers = CopyOffers()
        for text in ["a", "b", "a"] {
            offers.receive(text)
            let offer = try #require(offers.current)
            #expect(offer.text == text)
            offers.answer(offer, copied: true)
        }
        offers.receive("a")
        #expect(offers.current == nil)
    }
}
