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
        offers.answer(first, at: start)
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
        offers.answer(shown)
        #expect(offers.current?.text == "b")
    }
}
