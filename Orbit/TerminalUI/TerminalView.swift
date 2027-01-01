import GhosttyVt
import SwiftUI
import UIKit

/// Shows an emulator and takes touches, the keyboard and the clipboard for it. Scrolling is the system's own: the
/// content is as tall as the scrollback, and one canvas of the visible rows moves along in it.
final class TerminalView: UIScrollView {
    let emulator: Emulator
    /// Text for the program.
    var onInput: (String) -> Void = { _ in }
    var onGridSize: (RexSize) -> Void = { _ in }
    var onFontSize: (Double) -> Void = { _ in }
    var onOpenLink: (URL) -> Void = { _ in }
    var onSwipe: (Int) -> Void = { _ in }
    var onControlUsed: () -> Void = {}
    var onRiskyPaste: (String) -> Void = { _ in }
    var onLongPaste: (String) -> Void = { _ in }
    var isControlLatched = false
    var accent = UIColor.tintColor {
        didSet {
            canvas.accent = accent
            for handle in [startHandle, endHandle] { handle.color = accent }
        }
    }
    var fontSize = 13.0 {
        didSet { if fontSize != oldValue { fontChanged() } }
    }

    private let canvas: TerminalCanvas
    private let startHandle = SelectionHandle(), endHandle = SelectionHandle()
    private var frameLink: CADisplayLink?
    private var follows = true
    private var arranging = false
    private var grid: RexSize?
    private var wheel: (last: CGFloat, rest: CGFloat)?
    private var leftWord = false
    private var heldEnd = Emulator.SelectionEnd.end
    private var pinchStart = 13.0
    private var editMenu: UIEditMenuInteraction!
    private var menuLink: URL?
    private var repeating: (key: UIKeyboardHIDUsage, task: Task<Void, Never>)?
    private var document = TypedText()
    weak var inputDelegate: (any UITextInputDelegate)?
    lazy var tokenizer: any UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)
    var markedTextStyle: [NSAttributedString.Key: Any]?

    /// Far more than a finger scrolls in one go; the position returns to the middle afterwards.
    private static let wheelHeight: CGFloat = 200_000

    init(emulator: Emulator, fontSize: Double) {
        self.emulator = emulator
        self.fontSize = fontSize
        canvas = TerminalCanvas(emulator: emulator, font: TerminalFont(size: fontSize))
        super.init(frame: .zero)
        delegate = self
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        alwaysBounceHorizontal = false
        showsHorizontalScrollIndicator = false
        indicatorStyle = .white
        scrollsToTop = false
        keyboardDismissMode = .none
        addSubview(canvas)
        for handle in [startHandle, endHandle] {
            handle.isHidden = true
            handle.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragHandle)))
            addSubview(handle)
        }
        editMenu = UIEditMenuInteraction(delegate: self)
        addInteraction(editMenu)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPress)))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch)))
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swipe))
            swipe.direction = direction
            addGestureRecognizer(swipe)
        }
        pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
        isAccessibilityElement = true
        accessibilityLabel = "Terminal"
        accessibilityTraits = .allowsDirectInteraction
        emulator.setCellPixels(width: canvas.font.cell.width, height: canvas.font.cell.height)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a nib") }

    override var accessibilityValue: String? {
        get { emulator.visibleText }
        set {}
    }

    // MARK: Frames

    override func didMoveToWindow() {
        super.didMoveToWindow()
        frameLink?.invalidate()
        frameLink = nil
        guard window != nil else {
            stopRepeating()
            return
        }
        let link = CADisplayLink(target: FrameTarget(self), selector: #selector(FrameTarget.tick))
        link.add(to: .main, forMode: .common)
        frameLink = link
    }

    /// Something changed in the emulator; it is drawn with the next frame, and never while the view is not on screen.
    func setNeedsFrame() { frameLink?.isPaused = false }

    fileprivate func tick() {
        guard !emulator.isHeld else { return }
        frameLink?.isPaused = true
        draw()
    }

    private func draw() {
        let change = emulator.update()
        canvas.show(change)
        arrange()
    }

    private func fontChanged() {
        canvas.font = TerminalFont(size: fontSize)
        emulator.setCellPixels(width: canvas.font.cell.width, height: canvas.font.cell.height)
        measure()
        setNeedsFrame()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !arranging else { return }
        if grid == nil || canvas.viewSize != bounds.size {
            canvas.viewSize = bounds.size
            measure()
            arrange()
        }
    }

    private func measure() {
        guard bounds.width > 40, bounds.height > 20 else { return }
        let cell = canvas.font.cell
        let new = RexSize(columns: max(Int(bounds.width / cell.width), 2), rows: max(Int(bounds.height / cell.height), 1))
        guard new != grid else { return }
        grid = new
        onGridSize(new)
    }

    /// How much of the rows is above the top edge while the grid is taller than the view: a new size takes a moment,
    /// and another device may have set it. The cursor's row stays visible.
    private var hiddenRows: CGFloat {
        let height = canvas.font.cell.height
        let hidden = CGFloat(emulator.size.rows) * height - bounds.height
        guard hidden > 0 else { return 0 }
        guard let cursor = emulator.cursor else { return hidden }
        return min(max(CGFloat(cursor.row + 1) * height - bounds.height, 0), hidden)
    }

    /// Puts the canvas, the content's size and the handles where the emulator is now.
    private func arrange() {
        arranging = true
        defer { arranging = false }
        let cell = canvas.font.cell
        let scroll = emulator.scroll
        let gridHeight = CGFloat(emulator.size.rows) * cell.height
        let width = CGFloat(emulator.size.columns) * cell.width
        let contentWidth = width > bounds.width + cell.width ? width : bounds.width
        let canvasSize = CGSize(width: max(contentWidth, bounds.width), height: gridHeight + cell.height)

        if emulator.scrollsInProgram {
            let middle = Self.wheelHeight / 2
            if contentSize.height != Self.wheelHeight { contentSize = CGSize(width: contentWidth, height: Self.wheelHeight) }
            if wheel == nil {
                contentOffset.y = middle
                wheel = (middle, 0)
                showsVerticalScrollIndicator = false
            }
            canvas.frame = CGRect(origin: CGPoint(x: 0, y: contentOffset.y + -hiddenRows), size: canvasSize)
        } else {
            if wheel != nil {
                wheel = nil
                follows = true
                showsVerticalScrollIndicator = true
            }
            // The rows start at the top edge; what is left of the height stays free below the last one.
            let past = CGFloat(scroll.total - emulator.size.rows) * cell.height
            let size = CGSize(width: contentWidth, height: past + max(gridHeight, bounds.height))
            if contentSize != size { contentSize = size }
            if follows {
                if !isTracking { contentOffset.y = past + hiddenRows }
            } else if !isTracking, !isDecelerating, abs(contentOffset.y - CGFloat(scroll.top) * cell.height) >= cell.height {
                // Old rows left the scrollback: stay with the text.
                contentOffset.y = CGFloat(scroll.top) * cell.height
            }
            canvas.frame = CGRect(origin: CGPoint(x: 0, y: CGFloat(scroll.top) * cell.height), size: canvasSize)
        }
        placeHandles()
    }

    private func position(at point: CGPoint) -> Emulator.Position {
        let cell = canvas.font.cell
        return Emulator.Position(column: Int(((point.x - canvas.frame.minX) / cell.width).rounded(.down)),
                                 row: Int(((point.y - canvas.frame.minY) / cell.height).rounded(.down)))
    }

    // MARK: Touches

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        let position = position(at: gesture.location(in: self))
        if emulator.hasSelection {
            clearSelection()
        } else if let link = emulator.link(at: position) {
            onOpenLink(link)
        } else if !isFirstResponder {
            becomeFirstResponder()
        } else {
            type(emulator.encodeClick(at: position))
        }
    }

    @objc private func swipe(_ gesture: UISwipeGestureRecognizer) {
        guard !emulator.hasSelection else { return }
        onSwipe(gesture.direction == .left ? 1 : -1)
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .began { pinchStart = fontSize }
        guard gesture.state == .changed else { return }
        let size = TerminalFont.clamp((pinchStart * gesture.scale * 2).rounded() / 2)
        if size != fontSize {
            fontSize = size
            onFontSize(size)
        }
    }

    @objc private func longPress(_ gesture: UILongPressGestureRecognizer) {
        let position = position(at: gesture.location(in: self))
        switch gesture.state {
        case .began:
            menuLink = emulator.link(at: position)
            emulator.selectWord(at: position)
            heldEnd = .end
            leftWord = false
            UISelectionFeedbackGenerator(view: self).selectionChanged()
            draw()
        case .changed:
            // A finger that only trembles keeps the whole word.
            if !leftWord, let ends = emulator.selectionEnds, position.row == ends.start.row,
               (ends.start.column...max(ends.start.column, ends.end.column)).contains(position.column) { return }
            leftWord = true
            heldEnd = emulator.moveSelection(heldEnd, to: position)
            draw()
        case .ended:
            showMenu()
        default: break
        }
    }

    @objc private func dragHandle(_ gesture: UIPanGestureRecognizer) {
        guard let handle = gesture.view else { return }
        switch gesture.state {
        case .began:
            heldEnd = handle === startHandle ? .start : .end
            editMenu.dismissMenu()
        case .changed:
            // The finger is below the handle's knob; the text it points at is above.
            var point = gesture.location(in: self)
            point.y -= canvas.font.cell.height
            heldEnd = emulator.moveSelection(heldEnd, to: position(at: point))
            draw()
        case .ended, .cancelled:
            showMenu()
        default: break
        }
    }

    private func placeHandles() {
        guard let ends = emulator.selectionEnds else {
            startHandle.isHidden = true
            endHandle.isHidden = true
            return
        }
        let cell = canvas.font.cell
        func place(_ handle: SelectionHandle, _ position: Emulator.Position, right: Bool) {
            handle.isHidden = !(0..<emulator.size.rows).contains(position.row)
            handle.center = CGPoint(x: canvas.frame.minX + CGFloat(position.column + (right ? 1 : 0)) * cell.width,
                                    y: canvas.frame.minY + CGFloat(position.row + 1) * cell.height + SelectionHandle.knob / 2)
        }
        place(startHandle, ends.start, right: false)
        place(endHandle, ends.end, right: true)
    }

    private func clearSelection() {
        guard emulator.hasSelection else { return }
        emulator.clearSelection()
        menuLink = nil
        editMenu.dismissMenu()
        draw()
    }

    private func showMenu() {
        guard let ends = emulator.selectionEnds else { return }
        let row = min(max(ends.start.row, 0), emulator.size.rows - 1)
        let point = CGPoint(x: bounds.midX, y: canvas.frame.minY + CGFloat(row) * canvas.font.cell.height)
        editMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
    }

    // MARK: Input

    override var canBecomeFirstResponder: Bool { true }

    @discardableResult
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        canvas.showsFocus = isFirstResponder
        return became
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        canvas.showsFocus = isFirstResponder
        stopRepeating()
        return resigned
    }

    private func type(_ text: String) {
        guard !text.isEmpty else { return }
        if emulator.hasSelection { clearSelection() }
        if !follows {
            follows = true
            emulator.scroll(to: .max)
            setNeedsFrame()
        }
        onInput(text)
    }

    /// Presses a key that is not text. What was typed before it can no longer be corrected.
    func press(_ key: TerminalKey) {
        forgetTyped()
        type(emulator.encode(key))
    }

    private func forgetTyped() {
        guard !document.isEmpty else { return }
        inputDelegate?.textWillChange(self)
        document = TypedText()
        inputDelegate?.textDidChange(self)
    }

    private func typeText(_ text: String) {
        if isControlLatched {
            onControlUsed()
            if text.count == 1 {
                press(TerminalKey(text, .control))
                return
            }
        }
        // Several lines at once are not typed but come from the clipboard or dictation.
        if text.count > 1, text.contains(where: \.isNewline) { return checkedPaste(text) }
        for (index, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            if index > 0 { press(TerminalKey(.enter)) }
            guard !line.isEmpty else { continue }
            document.append(String(line))
            type(String(line))
        }
    }

    private func checkedPaste(_ text: String) {
        // Preparing it would block the app.
        if text.utf8.count > MachineTerminal.longestPaste { return onLongPaste(text) }
        if emulator.canPasteUnasked(text) { typePaste(text) } else { onRiskyPaste(text) }
    }

    func typePaste(_ text: String) {
        forgetTyped()
        type(emulator.encodePaste(text))
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(copy(_:)): emulator.hasSelection
        case #selector(paste(_:)): UIPasteboard.general.hasStrings
        case #selector(selectAll(_:)): true
        default: false
        }
    }

    override func copy(_ sender: Any?) {
        guard let text = emulator.selectedText else { return }
        UIPasteboard.general.string = text
        clearSelection()
    }

    override func paste(_ sender: Any?) {
        if let text = UIPasteboard.general.string { checkedPaste(text) }
    }

    /// From the system's paste button, which needs no permission.
    override func paste(itemProviders: [NSItemProvider]) {
        guard let provider = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let text else { return }
            Task { @MainActor [weak self] in self?.checkedPaste(text) }
        }
    }

    override func selectAll(_ sender: Any?) {
        emulator.selectAll()
        draw()
        // The menu that is closing would take the new one with it.
        Task { showMenu() }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = presses
        for press in presses {
            guard let key = press.key, document.marked.isEmpty, let terminalKey = TerminalKey(key) else { continue }
            rest.remove(press)
            self.press(terminalKey)
            startRepeating(key.keyCode, terminalKey)
        }
        if !rest.isEmpty { super.pressesBegan(rest, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.key?.keyCode == repeating?.key }) { stopRepeating() }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        stopRepeating()
        super.pressesCancelled(presses, with: event)
    }

    private func startRepeating(_ code: UIKeyboardHIDUsage, _ key: TerminalKey) {
        stopRepeating()
        repeating = (code, Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled {
                self?.press(key)
                try? await Task.sleep(for: .milliseconds(45))
            }
        })
    }

    private func stopRepeating() {
        repeating?.task.cancel()
        repeating = nil
    }
}

/// Keeps the display link from holding the view.
private final class FrameTarget {
    weak var view: TerminalView?

    init(_ view: TerminalView) { self.view = view }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        if let view { view.tick() } else { link.invalidate() }
    }
}

extension TerminalView: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !arranging else { return }
        let cell = canvas.font.cell
        if var wheel {
            wheel.rest += contentOffset.y - wheel.last
            wheel.last = contentOffset.y
            let steps = Int(wheel.rest / cell.height)
            wheel.rest -= CGFloat(steps) * cell.height
            self.wheel = wheel
            canvas.frame.origin.y = contentOffset.y - hiddenRows
            placeHandles()
            guard steps != 0 else { return }
            var position = position(at: panGestureRecognizer.location(in: self))
            position.column = min(max(position.column, 0), emulator.size.columns - 1)
            position.row = min(max(position.row, 0), emulator.size.rows - 1)
            onInput(String(repeating: emulator.encodeWheel(up: steps < 0, at: position), count: min(abs(steps), 12)))
            return
        }
        follows = contentOffset.y >= contentSize.height - bounds.height - 1
        let row = follows ? Int.max : Int(contentOffset.y / cell.height)
        if follows || max(row, 0) != emulator.scroll.top {
            emulator.scroll(to: row)
            draw()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { scrollEnded() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { scrollEnded() }
    }

    private func scrollEnded() {
        wheel = nil
        arrange()
    }
}

extension TerminalView: @MainActor UIEditMenuInteractionDelegate {
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        // The system's own actions, because only its "Paste" needs no permission.
        var actions = suggestedActions
        if let menuLink {
            actions.append(UIAction(title: String(localized: "Open Link")) { [weak self] _ in self?.onOpenLink(menuLink) })
        }
        return UIMenu(children: actions)
    }
}

// MARK: - Text input

private final class TextPlace: UITextPosition {
    let offset: Int
    init(_ offset: Int) { self.offset = offset }
}

private final class TextSpan: UITextRange {
    let range: Range<Int>
    init(_ range: Range<Int>) { self.range = range }
    override var start: UITextPosition { TextPlace(range.lowerBound) }
    override var end: UITextPosition { TextPlace(range.upperBound) }
    override var isEmpty: Bool { range.isEmpty }
}

extension TerminalView: UITextInput {
    var autocorrectionType: UITextAutocorrectionType { get { .no } set {} }
    var autocapitalizationType: UITextAutocapitalizationType { get { .none } set {} }
    var spellCheckingType: UITextSpellCheckingType { get { .no } set {} }
    var smartQuotesType: UITextSmartQuotesType { get { .no } set {} }
    var smartDashesType: UITextSmartDashesType { get { .no } set {} }
    var smartInsertDeleteType: UITextSmartInsertDeleteType { get { .no } set {} }
    var inlinePredictionType: UITextInlinePredictionType { get { .no } set {} }
    var keyboardAppearance: UIKeyboardAppearance { get { .dark } set {} }

    // Backspace always goes to the program, also for text that was there before.
    var hasText: Bool { true }

    func insertText(_ text: String) {
        document.marked = ""
        canvas.marked = ""
        typeText(text)
    }

    func deleteBackward() {
        if !document.marked.isEmpty {
            document.marked.removeLast()
            canvas.marked = document.marked
            return
        }
        document.removeLast()
        type(emulator.encode(TerminalKey(.backspace)))
    }

    private var length: Int { document.text.utf16.count }

    func text(in range: UITextRange) -> String? {
        guard let span = range as? TextSpan else { return nil }
        let units = Array(document.text.utf16)
        return String(decoding: units[span.range.clamped(to: 0..<units.count)], as: UTF16.self)
    }

    func replace(_ range: UITextRange, withText text: String) {
        guard let span = range as? TextSpan else { return }
        let edit = document.replace(span.range, with: text)
        let deletions = String(repeating: emulator.encode(TerminalKey(.backspace)), count: edit.deletions)
        guard edit.insertion.contains(where: \.isNewline) else { return type(deletions + edit.insertion) }
        type(deletions)
        forgetTyped()
        typeText(edit.insertion)
    }

    /// The cursor is always at the end; the program decides where it goes.
    var selectedTextRange: UITextRange? {
        get { TextSpan(length..<length) }
        set {}
    }

    var markedTextRange: UITextRange? {
        document.marked.isEmpty ? nil : TextSpan(document.typed.utf16.count..<length)
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        document.marked = markedText ?? ""
        canvas.marked = document.marked
    }

    func unmarkText() {
        let text = document.marked
        guard !text.isEmpty else { return }
        insertText(text)
    }

    var beginningOfDocument: UITextPosition { TextPlace(0) }
    var endOfDocument: UITextPosition { TextPlace(length) }

    func textRange(from start: UITextPosition, to end: UITextPosition) -> UITextRange? {
        guard let start = start as? TextPlace, let end = end as? TextPlace else { return nil }
        return TextSpan(min(start.offset, end.offset)..<max(start.offset, end.offset))
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        guard let place = position as? TextPlace, (0...length).contains(place.offset + offset) else { return nil }
        return TextPlace(place.offset + offset)
    }

    func position(from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        self.position(from: position, offset: direction == .left || direction == .up ? -offset : offset)
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
        guard let a = (position as? TextPlace)?.offset, let b = (other as? TextPlace)?.offset, a != b else { return .orderedSame }
        return a < b ? .orderedAscending : .orderedDescending
    }

    func offset(from: UITextPosition, to toPosition: UITextPosition) -> Int {
        ((toPosition as? TextPlace)?.offset ?? 0) - ((from as? TextPlace)?.offset ?? 0)
    }

    func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection) -> UITextPosition? {
        direction == .left || direction == .up ? range.start : range.end
    }

    func characterRange(byExtending position: UITextPosition, in direction: UITextLayoutDirection) -> UITextRange? {
        guard let place = position as? TextPlace else { return nil }
        return direction == .left || direction == .up ? TextSpan(0..<place.offset) : TextSpan(place.offset..<max(place.offset, length))
    }

    func baseWritingDirection(for position: UITextPosition, in direction: UITextStorageDirection) -> NSWritingDirection { .leftToRight }
    func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {}

    func firstRect(for range: UITextRange) -> CGRect { caretRect(for: range.start) }

    func caretRect(for position: UITextPosition) -> CGRect {
        convert(canvas.cursorRect, from: canvas)
    }

    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }
    func closestPosition(to point: CGPoint) -> UITextPosition? { endOfDocument }
    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? { range.end }
    func characterRange(at point: CGPoint) -> UITextRange? { nil }
}

extension TerminalKey {
    /// A hardware key the terminal takes itself; nil for text and for the system's shortcuts.
    @MainActor
    init?(_ key: UIKey) {
        let flags = key.modifierFlags
        guard !flags.contains(.command) else { return nil }
        var modifiers: Modifiers = []
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.alternate) { modifiers.insert(.alt) }

        let special: Special? = switch key.keyCode {
        case .keyboardEscape: .escape
        case .keyboardTab: .tab
        case .keyboardReturnOrEnter, .keypadEnter: .enter
        case .keyboardDeleteOrBackspace: .backspace
        case .keyboardDeleteForward: .delete
        case .keyboardInsert: .insert
        case .keyboardHome: .home
        case .keyboardEnd: .end
        case .keyboardPageUp: .pageUp
        case .keyboardPageDown: .pageDown
        case .keyboardUpArrow: .arrowUp
        case .keyboardDownArrow: .arrowDown
        case .keyboardLeftArrow: .arrowLeft
        case .keyboardRightArrow: .arrowRight
        case let code where (UIKeyboardHIDUsage.keyboardF1.rawValue...UIKeyboardHIDUsage.keyboardF12.rawValue).contains(code.rawValue):
            .function(code.rawValue - UIKeyboardHIDUsage.keyboardF1.rawValue + 1)
        default: nil
        }
        if let special {
            self.init(special, modifiers)
            return
        }
        let plain = key.charactersIgnoringModifiers
        guard plain.count == 1 else { return nil }
        if modifiers.contains(.control) {
            self.init(plain, modifiers)
        } else if modifiers.contains(.alt) {
            // Many keyboards need option for | @ [ ] { } \ and ~; only an option key without such a character means alt.
            guard key.characters == plain || key.characters.utf8.count != 1 else { return nil }
            self.init(plain, modifiers)
        } else {
            return nil
        }
    }
}

private final class SelectionHandle: UIView {
    static let knob: CGFloat = 14
    var color = UIColor.tintColor { didSet { dot.backgroundColor = color } }
    private let dot = UIView()

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        dot.frame = CGRect(x: 22 - Self.knob / 2, y: 22 - Self.knob / 2, width: Self.knob, height: Self.knob)
        dot.layer.cornerRadius = Self.knob / 2
        dot.backgroundColor = color
        addSubview(dot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a nib") }
}
