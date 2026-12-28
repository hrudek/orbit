import GhosttyVt
import SwiftUI

/// The emulator with the view that shows it, for `MachineTerminal`.
@MainActor
@Observable
final class TerminalSurface: TerminalScreen {
    @ObservationIgnored let emulator = Emulator(size: RexSize(columns: 80, rows: 24))
    @ObservationIgnored fileprivate(set) weak var view: TerminalView?
    /// The next typed character counts as pressed with control.
    var isControlLatched = false { didSet { view?.isControlLatched = isControlLatched } }
    /// Texts the program offers for the clipboard.
    fileprivate(set) var offers = CopyOffers()
    /// Pasted lines that would run at once.
    fileprivate(set) var riskyPaste: String?
    private(set) var background = UIColor(Emulator.defaultBackground)

    func dropQuestions() {
        offers.clear()
        riskyPaste = nil
    }

    func startOver() {
        emulator.startOver()
        changed()
    }

    func expectSnapshot() { emulator.expectSnapshot() }

    func feed(_ data: Data) {
        emulator.feed(data)
        view?.setNeedsFrame()
    }

    func resized(_ size: RexSize) -> Bool {
        let readable = emulator.resized(size)
        changed()
        return readable
    }

    func apply(_ theme: RexTheme) {
        emulator.apply(theme)
        background = UIColor(theme.background.flatMap(Emulator.color) ?? Emulator.defaultBackground)
        changed()
    }

    private func changed() { view?.setNeedsFrame() }

    func press(_ special: TerminalKey.Special) {
        var modifiers: TerminalKey.Modifiers = []
        if isControlLatched {
            modifiers = .control
            isControlLatched = false
        }
        view?.press(TerminalKey(special, modifiers))
    }

    func type(_ text: String) { view?.insertText(text) }

    /// Takes what the card showed, because a newer offer may have come since.
    func answer(_ offer: CopyOffers.Offer, copies: Bool) {
        if copies { UIPasteboard.general.string = offer.text }
        offers.answer(offer, copied: copies)
    }

    func answerRiskyPaste(_ text: String, pastes: Bool) {
        if pastes { view?.typePaste(text) }
        riskyPaste = nil
    }

    func focus() { view?.becomeFirstResponder() }
}

struct TerminalSurfaceView: UIViewRepresentable {
    let surface: TerminalSurface
    let terminal: MachineTerminal
    @Binding var fontSize: Double
    @Environment(\.orbitTheme) private var theme
    @Environment(\.openURL) private var openURL

    func makeUIView(context: Context) -> TerminalView {
        let view = TerminalView(emulator: surface.emulator, fontSize: fontSize)
        surface.view = view
        let terminal = terminal, surface = surface
        view.onInput = { terminal.send($0) }
        view.onGridSize = { terminal.fit($0) }
        view.onSwipe = { terminal.step($0) }
        view.onControlUsed = { surface.isControlLatched = false }
        surface.emulator.onReply = { terminal.reply($0) }
        surface.emulator.onCopy = { surface.offers.receive($0) }
        view.onRiskyPaste = { surface.riskyPaste = $0 }
        view.onLongPaste = { terminal.refusePaste($0) }
        return view
    }

    func updateUIView(_ view: TerminalView, context: Context) {
        view.onFontSize = { fontSize = $0 }
        view.onOpenLink = { openURL($0) }
        view.accent = UIColor(theme.accent)
        view.backgroundColor = surface.background
        view.fontSize = fontSize
    }

    static func dismantleUIView(_ view: TerminalView, coordinator: ()) { view.resignFirstResponder() }
}

/// The system's paste button: reading the clipboard any other way asks for permission first.
struct TerminalPasteButton: UIViewRepresentable {
    let surface: TerminalSurface

    func makeUIView(context: Context) -> UIPasteControl {
        let look = UIPasteControl.Configuration()
        look.displayMode = .iconOnly
        look.cornerStyle = .capsule
        look.baseForegroundColor = .white
        look.baseBackgroundColor = UIColor(white: 0.24, alpha: 1)
        return UIPasteControl(configuration: look)
    }

    func updateUIView(_ control: UIPasteControl, context: Context) { control.target = surface.view }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPasteControl, context: Context) -> CGSize? { CGSize(width: 40, height: 32) }
}
