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
    private(set) var background = UIColor(Emulator.defaultBackground)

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
    func paste() { view?.pasteFromClipboard() }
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
        surface.emulator.onCopy = { UIPasteboard.general.string = $0 }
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
