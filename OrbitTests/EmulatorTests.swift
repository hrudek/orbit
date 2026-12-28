#if canImport(GhosttyVt)
import CoreText
import Foundation
import GhosttyVt
import Testing
import UIKit

@MainActor
struct EmulatorTests {
    private func emulator(_ text: String = "", columns: Int = 20, rows: Int = 4) -> Emulator {
        let emulator = Emulator(size: RexSize(columns: columns, rows: rows))
        emulator.feed(Data(text.utf8))
        _ = emulator.update()
        return emulator
    }

    private func snapshot(of text: String, columns: Int, rows: Int) throws -> Data {
        var terminal: GhosttyTerminal?
        ghostty_terminal_new(nil, &terminal, UInt16(columns), UInt16(rows))
        defer { ghostty_terminal_free(terminal) }
        var limit = 4096
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_CONTINUATION_MAX_BYTES, &limit)
        ghostty_terminal_vt_write(terminal, Array(text.utf8), text.utf8.count)
        var count = 0
        ghostty_snapshot_encode_buf(terminal, nil, 0, &count)
        var bytes = [UInt8](repeating: 0, count: count)
        try #require(ghostty_snapshot_encode_buf(terminal, &bytes, count, &count) == GHOSTTY_SUCCESS)
        return Data(bytes.prefix(count))
    }

    @Test func colorsStylesAndWideCharacters() {
        let screen = emulator("\u{1b}[1;31mR\u{1b}[0m\u{1b}[48;2;1;2;3mB\u{1b}[0m漢👩‍💻e\u{301}\u{1b}[4:3mu")
        let cells = screen.rows[0].cells
        #expect(cells[0].text == "R" && cells[0].style == .bold && cells[0].foreground != nil)
        #expect(cells[1].background == Emulator.RGB(r: 1, g: 2, b: 3))
        #expect(cells[2].text == "漢" && cells[2].width == 2 && cells[3].text.isEmpty)
        #expect(cells[4].text.unicodeScalars.first == "👩" && cells[4].width == 2)
        #expect(cells.contains { $0.text == "e\u{301}" })
        #expect(cells.contains { $0.text == "u" && $0.underline == .curly })
        #expect(emulator("\u{1b}[?2027h👩‍💻").rows[0].cells[0].text == "👩‍💻")
    }

    @Test func redrawsOnlyWhatChanged() {
        let screen = emulator("one\r\ntwo\r\n")
        #expect(screen.update() == .none)
        screen.feed(Data("x".utf8))
        #expect(screen.update() == .rows([2]))
        #expect(screen.cursor == .init(column: 1, row: 2, shape: .block))
        screen.feed(Data("\u{1b}[?25l".utf8))
        _ = screen.update()
        #expect(screen.cursor == nil)
    }

    @Test func scrollsBackAndFollowsOutputAgain() {
        let screen = emulator((1...10).map { "line \($0)" }.joined(separator: "\r\n"))
        #expect(screen.scroll.total == 10 && screen.scroll.top == 6)
        screen.scroll(to: 2)
        _ = screen.update()
        #expect(screen.visibleText.hasPrefix("line 3"))
        screen.feed(Data("\r\nline 11".utf8))
        _ = screen.update()
        #expect(screen.visibleText.hasPrefix("line 3"))
        screen.scroll(to: 100)
        _ = screen.update()
        #expect(screen.visibleText.hasSuffix("line 11"))
        screen.feed(Data("\u{1b}[?1049h".utf8))
        #expect(screen.isAlternateScreen && screen.scrollsInProgram)
    }

    @Test func takesOverASnapshotAndTheOutputAfterIt() throws {
        let screen = emulator("old")
        screen.expectSnapshot()
        let data = try snapshot(of: (1...9).map { "s\($0)" }.joined(separator: "\r\n"), columns: 30, rows: 5) + Data(" live".utf8)
        screen.feed(data.prefix(50))
        screen.feed(data.dropFirst(50))
        #expect(screen.resized(RexSize(columns: 30, rows: 5)))
        _ = screen.update()
        #expect(screen.visibleText == "s5\ns6\ns7\ns8\ns9 live")
        #expect(screen.scroll.total == 9)
        #expect(screen.background == Emulator.defaultBackground)

        screen.expectSnapshot()
        screen.feed(Data("no snapshot".utf8))
        #expect(!screen.resized(RexSize(columns: 10, rows: 2)))
        screen.feed(Data("goes on".utf8))
        _ = screen.update()
        #expect(screen.visibleText == "goes on" && screen.size == RexSize(columns: 10, rows: 2))
    }

    @Test func resizeWrapsAndUnwraps() {
        let screen = emulator("abcdefghijklmnop")
        screen.resized(RexSize(columns: 8, rows: 6))
        _ = screen.update()
        #expect(screen.visibleText == "abcdefgh\nijklmnop" && screen.rows[0].wraps)
        screen.resized(RexSize(columns: 20, rows: 4))
        _ = screen.update()
        #expect(screen.visibleText == "abcdefghijklmnop")
    }

    @Test func keys() {
        let screen = emulator()
        #expect(screen.encode(TerminalKey("c", .control)) == "\u{3}")
        #expect(screen.encode(TerminalKey("[", .control)) == "\u{1b}")
        #expect(emulator("\u{1b}[>1u").encode(TerminalKey("[", .control)) == "\u{1b}[91;5u")
        #expect(screen.encode(TerminalKey(" ", .control)) == "\0")
        #expect(screen.encode(TerminalKey("b", .alt)) == "\u{1b}b")
        #expect(screen.encode(TerminalKey(.enter)) == "\r")
        #expect(screen.encode(TerminalKey(.backspace)) == "\u{7f}")
        #expect(screen.encode(TerminalKey(.tab, .shift)) == "\u{1b}[Z")
        #expect(screen.encode(TerminalKey(.arrowLeft, .control)) == "\u{1b}[1;5D")
        #expect(screen.encode(TerminalKey(.function(5))) == "\u{1b}[15~")
        #expect(screen.encode(TerminalKey(.arrowUp)) == "\u{1b}[A")
        screen.feed(Data("\u{1b}[?1h".utf8))
        #expect(screen.encode(TerminalKey(.arrowUp)) == "\u{1b}OA")
    }

    @Test func pasteIsBracketedWhenAsked() {
        let screen = emulator()
        #expect(screen.encodePaste("a\nb") == "a\rb" && screen.encodePaste("a\r\nb") == "a\rb")
        screen.feed(Data("\u{1b}[?2004h".utf8))
        #expect(screen.encodePaste("a\nb") == "\u{1b}[200~a\nb\u{1b}[201~")
        // The end marker inside the text must not end the paste.
        let tricky = screen.encodePaste("x\u{1b}[201~\nrm\u{9b}201~\u{3}").dropFirst(6).dropLast(6)
        #expect(!tricky.unicodeScalars.contains { $0.properties.generalCategory == .control && $0 != "\n" })
    }

    @Test func severalLinesAreOnlyPastedUnaskedInBrackets() {
        let screen = emulator()
        #expect(screen.canPasteUnasked("git status"))
        #expect(!screen.canPasteUnasked("a\nb") && !screen.canPasteUnasked("a\r"))
        screen.feed(Data("\u{1b}[?2004h".utf8))
        #expect(screen.canPasteUnasked("a\nb"))
        screen.startOver()
        #expect(!screen.canPasteUnasked("a\nb"))
    }

    @Test(arguments: [50, 80, 200]) func keepsTenThousandLines(columns: Int) {
        let screen = emulator(columns: columns, rows: 24)
        let lines = (1...20000).map { "\u{1b}[3\($0 % 7 + 1)mline \($0)\u{1b}[0m of a build" }.joined(separator: "\r\n")
        screen.feed(Data(lines.utf8))
        // Old lines go in whole pages of a few hundred.
        #expect((9_000...10_100).contains(screen.scroll.total))
        #expect(screen.memory < 32 << 20)
        print("scrollback \(columns) columns: \(screen.scroll.total) lines, \(screen.memory / 1024) KiB")
    }

    @Test func wheelAndClickGoToAProgramThatWantsThem() {
        let screen = emulator("\u{1b}[?1049h")
        #expect(screen.encodeWheel(up: true, at: .init(column: 0, row: 0)) == "\u{1b}[A")
        #expect(screen.encodeClick(at: .init(column: 2, row: 1)).isEmpty)
        screen.feed(Data("\u{1b}[?1000h\u{1b}[?1006h".utf8))
        #expect(screen.encodeWheel(up: false, at: .init(column: 2, row: 1)) == "\u{1b}[<65;3;2M")
        #expect(screen.encodeClick(at: .init(column: 2, row: 1)) == "\u{1b}[<0;3;2M\u{1b}[<0;3;2m")
    }

    @Test func selection() {
        let screen = emulator("hello brave world")
        screen.selectWord(at: .init(column: 7, row: 0))
        #expect(screen.selectedText == "brave")
        #expect(screen.moveSelection(.end, to: .init(column: 16, row: 0)) == .end)
        #expect(screen.selectedText == "brave world")
        // The end passes the start: from there the finger holds the start.
        #expect(screen.moveSelection(.end, to: .init(column: 0, row: 0)) == .start)
        #expect(screen.selectedText == "hello b")
        _ = screen.update()
        #expect(screen.rows[0].selection == 0...6)
        screen.clearSelection()
        #expect(!screen.hasSelection)
        screen.selectAll()
        #expect(screen.selectedText == "hello brave world")
    }

    @Test func links() {
        let screen = emulator("see https://example.com/a/long/path now \u{1b}]8;;https://example.org\u{1b}\\here\u{1b}]8;;\u{1b}\\", rows: 6)
        #expect(screen.link(at: .init(column: 6, row: 0)) == URL(string: "https://example.com/a/long/path"))
        // The same address on the wrapped row.
        #expect(screen.link(at: .init(column: 2, row: 1)) == URL(string: "https://example.com/a/long/path"))
        #expect(screen.link(at: .init(column: 1, row: 0)) == nil)
        #expect(screen.link(at: .init(column: 1, row: 2)) == URL(string: "https://example.org"))
        #expect(emulator("\u{1b}]8;;file:///etc/hosts\u{1b}\\here").link(at: .init(column: 1, row: 0)) == nil)
    }

    @Test func answersAndClipboard() {
        let screen = emulator()
        var replies = Data(), copied: String?
        screen.onReply = { replies += $0 }
        screen.onCopy = { copied = $0 }
        screen.feed(Data("\u{1b}[6n\u{1b}]52;c;aGk=\u{7}\u{1b}]52;c;?\u{7}".utf8))
        #expect(String(decoding: replies, as: UTF8.self) == "\u{1b}[1;1R")
        #expect(copied == "hi")
        copied = nil
        screen.feed(Data("\u{1b}]52;c;\(Data(repeating: 65, count: 200_000).base64EncodedString())\u{7}".utf8))
        #expect(copied == nil)
    }

    @Test func aThemeColorsTheScreen() {
        let screen = emulator()
        screen.apply(RexTheme(foreground: "102030", background: "#010203", palette: ["1=0A0B0C"]))
        screen.feed(Data("\u{1b}[31mx".utf8))
        _ = screen.update()
        #expect(screen.background == Emulator.RGB(r: 1, g: 2, b: 3))
        #expect(screen.rows[0].cells[0].foreground == Emulator.RGB(r: 10, g: 11, b: 12))
    }

    /// Fast output: 4 MB of coloured lines, drawn sixty times.
    @Test func keepsUpWithFastOutput() {
        let screen = emulator(columns: 80, rows: 50)
        let block = Data(String(repeating: "\u{1b}[32mok\u{1b}[0m  building module number 1234 of the project\r\n", count: 1300).utf8)
        let time = ContinuousClock().measure {
            for _ in 0..<60 {
                screen.feed(block)
                _ = screen.update()
            }
        }
        print("fast output: \(block.count * 60 / 1_000_000) MB in \(time)")
        #expect(time < .seconds(10))
    }

    /// What the system's paste button hands over takes the same way as every other paste.
    @Test func thePasteButtonAsksForSeveralLinesToo() async throws {
        let view = TerminalView(emulator: emulator(), fontSize: 12)
        var asked: [String] = [], typed = ""
        view.onRiskyPaste = { asked.append($0) }
        view.onInput = { typed += $0 }
        view.paste(itemProviders: [NSItemProvider(object: "one\ntwo" as NSString)])
        view.paste(itemProviders: [NSItemProvider(object: "ls" as NSString)])
        let deadline = ContinuousClock.now + .seconds(10)
        while asked.isEmpty || typed.isEmpty, .now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(asked == ["one\ntwo"])
        #expect(typed == "ls")
    }

    /// A correction by the system can bring lines, too.
    @Test func aReplacementAsksForSeveralLinesToo() throws {
        let view = TerminalView(emulator: emulator(), fontSize: 12)
        var asked: [String] = [], typed = ""
        view.onRiskyPaste = { asked.append($0) }
        view.onInput = { typed += $0 }
        view.insertText("abc")
        let all = try #require(view.textRange(from: view.beginningOfDocument, to: view.endOfDocument))
        view.replace(all, withText: "one\ntwo\n")
        #expect(asked == ["one\ntwo\n"] && typed == "abc\u{7f}\u{7f}\u{7f}")
        view.insertText("\r\n")
        #expect(typed.hasSuffix("\u{7f}\r") && asked.count == 1)
    }

    /// What a card shows as it is must leave ink in the card's font. Not on the main actor, which other tests wait for.
    @Test nonisolated func everyShownCharacterHasAGlyph() {
        let font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        // Of the large blocks that are all alike, every 16th.
        let large: [ClosedRange<UInt32>] = [0x3400...0x9FFF, 0xAC00...0xD7A3]
        let shown = (UInt32(0x21)...0x1FFFF).filter { value in value % 16 == 0 || !large.contains { $0.contains(value) } }
            .compactMap(Unicode.Scalar.init).filter { LegibleText("a\($0)").rows[0].unicodeScalars.contains($0) }
        var blank: [String] = []
        for start in stride(from: 0, to: shown.count, by: 200) {
            let text = NSMutableAttributedString(), part = shown[start..<min(start + 200, shown.count)]
            var places: [(Unicode.Scalar, NSRange)] = []
            for scalar in part {
                places.append((scalar, NSRange(location: text.length, length: String(scalar).utf16.count)))
                text.append(NSAttributedString(string: "\(scalar) ", attributes: [.font: font]))
            }
            var inked = IndexSet()
            for run in CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as! [CTRun] {
                let count = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: 0)
                var glyphs = [CGGlyph](repeating: 0, count: count), indices = [CFIndex](repeating: 0, count: count)
                var bounds = [CGRect](repeating: .zero, count: count)
                CTRunGetGlyphs(run, all, &glyphs)
                CTRunGetStringIndices(run, all, &indices)
                let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                CTFontGetBoundingRectsForGlyphs(used, .horizontal, glyphs, &bounds, count)
                for (index, ink) in zip(indices, bounds) where ink.width >= 0.3 && ink.height >= 0.3 { inked.insert(index) }
            }
            blank += places.filter { !inked.intersects(integersIn: Range($0.1)!) }.map { String($0.0.value, radix: 16) }
        }
        #expect(shown.count > 5000)
        #expect(blank.isEmpty)
    }
}
#endif
