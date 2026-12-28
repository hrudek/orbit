import CoreText
import GhosttyVt
import UIKit

/// Draws the visible rows, and only those that changed.
final class TerminalCanvas: UIView {
    var font: TerminalFont { didSet { setNeedsDisplay() } }
    var accent = UIColor.tintColor
    var viewSize = CGSize.zero
    var showsFocus = false { didSet { if showsFocus != oldValue { redraw(row: emulator.cursor?.row) } } }
    /// Text an input method works on, shown at the cursor.
    var marked = "" { didSet { if marked != oldValue { redraw(row: emulator.cursor?.row) } } }

    private let emulator: Emulator

    init(emulator: Emulator, font: TerminalFont) {
        self.emulator = emulator
        self.font = font
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = true
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a nib") }

    func show(_ change: Emulator.Change) {
        switch change {
        case .none: break
        case .rows(let rows): for row in rows { redraw(row: row) }
        case .all:
            backgroundColor = UIColor(emulator.background)
            setNeedsDisplay()
        }
    }

    private func redraw(row: Int?) {
        guard let row else { return }
        setNeedsDisplay(CGRect(x: 0, y: CGFloat(row) * font.cell.height, width: bounds.width, height: font.cell.height))
    }

    var cursorRect: CGRect {
        guard let cursor = emulator.cursor else { return .zero }
        return CGRect(x: CGFloat(cursor.column) * font.cell.width, y: CGFloat(cursor.row) * font.cell.height,
                      width: font.cell.width * CGFloat(cursor.width), height: font.cell.height)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setFillColor(UIColor(emulator.background).cgColor)
        context.fill(rect)
        // Glyphs are drawn upwards from the baseline, the view's coordinates go down.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let first = max(Int(rect.minY / font.cell.height), 0)
        let last = min(Int((rect.maxY / font.cell.height).rounded(.up)), emulator.rows.count)
        guard first < last else { return }
        for index in first..<last { draw(emulator.rows[index], at: index, in: context) }
        if !marked.isEmpty { drawMarked(in: context) }
    }

    private func colors(of cell: Emulator.Cell) -> (text: Emulator.RGB, fill: Emulator.RGB?) {
        let text = cell.foreground ?? emulator.foreground
        return cell.style.contains(.inverse) ? (cell.background ?? emulator.background, text) : (text, cell.background)
    }

    private func draw(_ row: Emulator.Row, at index: Int, in context: CGContext) {
        let size = font.cell
        let top = CGFloat(index) * size.height
        let cursor = emulator.cursor.flatMap { $0.row == index ? $0 : nil }

        func fill(_ columns: Range<Int>, _ color: CGColor) {
            context.setFillColor(color)
            context.fill(CGRect(x: CGFloat(columns.lowerBound) * size.width, y: top,
                                width: CGFloat(columns.count) * size.width, height: size.height))
        }
        var start = 0
        while start < row.cells.count {
            let color = colors(of: row.cells[start]).fill
            var end = start + 1
            while end < row.cells.count, colors(of: row.cells[end]).fill == color { end += 1 }
            if let color { fill(start..<end, UIColor(color).cgColor) }
            start = end
        }
        if let selection = row.selection { fill(selection.lowerBound..<selection.upperBound + 1, accent.withAlphaComponent(0.38).cgColor) }

        var covered: Int?
        if let cursor {
            let color = UIColor(emulator.cursorColor ?? emulator.foreground)
            let rect = cursorRect
            context.setFillColor(color.cgColor)
            context.setStrokeColor(color.cgColor)
            switch cursor.shape {
            case _ where !showsFocus: context.stroke(rect.insetBy(dx: 0.5, dy: 0.5), width: 1)
            case .block:
                context.fill(rect)
                covered = cursor.column
            case .bar: context.fill(CGRect(x: rect.minX, y: rect.minY, width: 2, height: rect.height))
            case .underline: context.fill(CGRect(x: rect.minX, y: rect.maxY - 2, width: rect.width, height: 2))
            }
        }

        var run = GlyphRun()
        for (column, cell) in row.cells.enumerated() where !cell.text.isEmpty || cell.underline != .none || !cell.style.isDisjoint(with: [.strikethrough, .overline]) {
            var color = colors(of: cell).text
            if column == covered { color = colors(of: cell).fill ?? emulator.background }
            let alpha: CGFloat = cell.style.contains(.faint) ? 0.55 : 1
            let x = CGFloat(column) * size.width
            decorate(cell, color: color, x: x, top: top, in: context)
            guard !cell.text.isEmpty, cell.text != " ", !cell.style.contains(.invisible) else { continue }
            switch font.shape(of: cell.text, bold: cell.style.contains(.bold), italic: cell.style.contains(.italic), wide: cell.width == 2) {
            case .glyph(let glyphFont, let glyph):
                if !run.takes(glyphFont, color, alpha) {
                    run.draw(in: context)
                    run = GlyphRun(font: glyphFont, color: color, alpha: alpha)
                }
                run.glyphs.append(glyph)
                run.positions.append(CGPoint(x: x, y: -(top + font.ascent)))
            case .line(let line):
                context.setFillColor(UIColor(color).withAlphaComponent(alpha).cgColor)
                context.textPosition = CGPoint(x: x, y: top + font.ascent)
                CTLineDraw(line, context)
                context.textPosition = .zero
            }
        }
        run.draw(in: context)
    }

    private func decorate(_ cell: Emulator.Cell, color: Emulator.RGB, x: CGFloat, top: CGFloat, in context: CGContext) {
        guard cell.underline != .none || !cell.style.isDisjoint(with: [.strikethrough, .overline]) else { return }
        let width = font.cell.width * CGFloat(cell.width)
        let thickness = max(font.size / 14, 0.7)
        let base = top + font.ascent + thickness * 1.6
        context.setFillColor(UIColor(cell.underlineColor ?? color).cgColor)
        context.setStrokeColor(UIColor(cell.underlineColor ?? color).cgColor)
        func line(_ y: CGFloat) { context.fill(CGRect(x: x, y: y, width: width, height: thickness)) }
        switch cell.underline {
        case .none: break
        case .single: line(base)
        case .double:
            line(base - thickness * 0.6)
            line(base + thickness * 1.2)
        case .curly:
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x, y: base))
            for step in 0..<2 {
                let from = x + width / 2 * CGFloat(step)
                path.addQuadCurve(to: CGPoint(x: from + width / 2, y: base),
                                  control: CGPoint(x: from + width / 4, y: base + (step == 0 ? -1 : 1) * thickness * 2.4))
            }
            context.addPath(path)
            context.setLineWidth(thickness)
            context.strokePath()
        case .dotted, .dashed:
            let dash = width / (cell.underline == .dotted ? 4 : 2)
            for step in 0..<Int((width / dash).rounded()) where step.isMultiple(of: 2) {
                context.fill(CGRect(x: x + dash * CGFloat(step), y: base, width: dash, height: thickness))
            }
        }
        context.setFillColor(UIColor(color).cgColor)
        if cell.style.contains(.strikethrough) { line(top + font.ascent - font.size * 0.28) }
        if cell.style.contains(.overline) { line(top) }
    }

    private func drawMarked(in context: CGContext) {
        let text = NSAttributedString(string: marked, attributes: [
            .font: font.regular as UIFont, .foregroundColor: UIColor(emulator.foreground),
            .backgroundColor: UIColor(emulator.background), .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        text.draw(at: cursorRect.origin)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    }
}

/// Neighbouring glyphs of one font and colour, drawn together.
private struct GlyphRun {
    var font: CTFont?
    var color = Emulator.RGB()
    var alpha: CGFloat = 1
    var glyphs: [CGGlyph] = []
    var positions: [CGPoint] = []

    func takes(_ font: CTFont, _ color: Emulator.RGB, _ alpha: CGFloat) -> Bool {
        self.font === font && self.color == color && self.alpha == alpha
    }

    func draw(in context: CGContext) {
        guard let font, !glyphs.isEmpty else { return }
        context.setFillColor(UIColor(color).withAlphaComponent(alpha).cgColor)
        CTFontDrawGlyphs(font, glyphs, positions, glyphs.count, context)
    }
}

/// The system's monospaced font in the four styles, with the size of a cell and the glyphs found so far.
@MainActor
final class TerminalFont {
    enum Shape {
        case glyph(CTFont, CGGlyph)
        case line(CTLine)
    }

    static let sizes = 7.0...28.0
    static func clamp(_ size: Double) -> Double { min(max(size, sizes.lowerBound), sizes.upperBound) }

    let size: Double
    let cell: CGSize
    let ascent: CGFloat
    let regular: CTFont
    private let fonts: [CTFont]
    private var shapes: [Key: Shape] = [:]

    private struct Key: Hashable {
        var text: String
        var style: Int
    }

    init(size: Double) {
        self.size = size
        func font(_ weight: UIFont.Weight, italic: Bool) -> CTFont {
            let font = UIFont.monospacedSystemFont(ofSize: size, weight: weight)
            guard italic, let slanted = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic))
            else { return font }
            return UIFont(descriptor: slanted, size: size)
        }
        fonts = [font(.regular, italic: false), font(.bold, italic: false), font(.regular, italic: true), font(.bold, italic: true)]
        regular = fonts[0]
        var glyph = CGGlyph(), advance = CGSize.zero, character: UniChar = 0x30
        CTFontGetGlyphsForCharacters(regular, &character, &glyph, 1)
        CTFontGetAdvancesForGlyphs(regular, .horizontal, &glyph, &advance, 1)
        // Whole pixels, so filled cells meet without a gap.
        let scale = UITraitCollection.current.displayScale
        func pixels(_ value: CGFloat) -> CGFloat { (value * scale).rounded(.up) / scale }
        ascent = pixels(CTFontGetAscent(regular))
        cell = CGSize(width: (advance.width * scale).rounded() / scale,
                      height: ascent + pixels(CTFontGetDescent(regular) + CTFontGetLeading(regular)))
    }

    func shape(of text: String, bold: Bool, italic: Bool, wide: Bool) -> Shape {
        let style = (bold ? 1 : 0) + (italic ? 2 : 0)
        let key = Key(text: text, style: style)
        if let shape = shapes[key] { return shape }
        if shapes.count > 4000 { shapes.removeAll() }
        let shape = makeShape(text, font: fonts[style], wide: wide)
        shapes[key] = shape
        return shape
    }

    private func makeShape(_ text: String, font: CTFont, wide: Bool) -> Shape {
        guard text.unicodeScalars.count == 1 else { return line(text, font) }
        let characters = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        if CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count) { return .glyph(font, glyphs[0]) }
        // A narrow symbol such as a record sign has a picture too; the terminal wants its text form.
        let wanted = wide ? text : text + "\u{FE0E}"
        let fallback = CTFontCreateForString(font, wanted as CFString, CFRange(location: 0, length: wanted.utf16.count))
        if CTFontGetGlyphsForCharacters(fallback, characters, &glyphs, characters.count) { return .glyph(fallback, glyphs[0]) }
        return line(text, font)
    }

    private func line(_ text: String, _ font: CTFont) -> Shape {
        let string = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ])
        return .line(CTLineCreateWithAttributedString(string))
    }
}

extension UIColor {
    convenience init(_ color: Emulator.RGB) {
        self.init(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: 1)
    }
}
