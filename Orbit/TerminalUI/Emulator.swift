import Foundation
import GhosttyVt

/// A terminal's screen and scrollback: takes the bytes a program writes and gives the rows to draw. Wraps libghostty-vt.
@MainActor
final class Emulator {
    typealias RGB = GhosttyColorRgb

    struct Cell: Equatable {
        /// Empty for a blank cell and for the second half of a wide character.
        var text = ""
        var width = 1
        var foreground: RGB?
        var background: RGB?
        var underlineColor: RGB?
        var style: Style = []
        var underline: Underline = .none
    }

    struct Style: OptionSet {
        let rawValue: UInt16
        static let bold = Style(rawValue: 1), italic = Style(rawValue: 2), faint = Style(rawValue: 4)
        static let inverse = Style(rawValue: 16), invisible = Style(rawValue: 32), strikethrough = Style(rawValue: 64)
        static let overline = Style(rawValue: 128)
    }

    enum Underline: UInt16 { case none, single, double, curly, dotted, dashed }

    struct Row: Equatable {
        var cells: [Cell] = []
        var selection: ClosedRange<Int>?
        /// The line goes on in the next row.
        var wraps = false
    }

    struct Cursor: Equatable {
        enum Shape { case bar, block, underline }
        var column: Int
        var row: Int
        var shape: Shape
        var width = 1
    }

    /// A cell of the visible part; row 0 is its top.
    struct Position: Equatable {
        var column: Int
        var row: Int
    }

    enum SelectionEnd { case start, end }

    enum Change: Equatable { case none, rows(IndexSet), all }

    private(set) var size: RexSize
    /// What the program wants to send back, such as an answer to a query.
    var onReply: ((Data) -> Void)?
    /// Text the program offers for the clipboard. Any output can do that, so only the user may put it there.
    var onCopy: ((String) -> Void)?
    var onBell: (() -> Void)?
    private(set) var rows: [Row] = []
    private(set) var cursor: Cursor?
    private(set) var background = Emulator.defaultBackground
    private(set) var foreground = Emulator.defaultForeground
    private(set) var cursorColor: RGB?

    private static let maxOfferedBytes = 100_000
    /// The lines that stay to scroll back to. The bytes limit very wide or colourful ones.
    private static let scrollbackLines = 10_000, scrollbackBytes = 24 << 20

    static let defaultBackground = RGB(r: 0x11, g: 0x14, b: 0x1A)
    static let defaultForeground = RGB(r: 0xD9, g: 0xDF, b: 0xE7)

    private var terminal: GhosttyTerminal
    private var render: GhosttyRenderState?
    private var rowIterator: GhosttyRenderStateRowIterator?
    private var cellIterator: GhosttyRenderStateRowCells?
    private var keyEncoder: GhosttyKeyEncoder?
    private var mouseEncoder: GhosttyMouseEncoder?
    private var snapshot: Data?
    private var theme: RexTheme?
    private var cellPixels = (width: UInt32(8), height: UInt32(16))
    private var holdStarted: ContinuousClock.Instant?
    private var palette: [RGB] = []

    init(size: RexSize) {
        self.size = size
        terminal = Self.newTerminal(size)
        ghostty_render_state_new(nil, &render)
        ghostty_render_state_row_iterator_new(nil, &rowIterator)
        ghostty_render_state_row_cells_new(nil, &cellIterator)
        ghostty_key_encoder_new(nil, &keyEncoder)
        ghostty_mouse_encoder_new(nil, &mouseEncoder)
        // One more row below, which shows while the view stands between two rows.
        var overscan = GhosttyRenderStateOverscan(above: 0, below: 1)
        ghostty_render_state_set(render, GHOSTTY_RENDER_STATE_OPT_OVERSCAN, &overscan)
        configure()
    }

    isolated deinit {
        ghostty_mouse_encoder_free(mouseEncoder)
        ghostty_key_encoder_free(keyEncoder)
        ghostty_render_state_row_cells_free(cellIterator)
        ghostty_render_state_row_iterator_free(rowIterator)
        ghostty_render_state_free(render)
        ghostty_terminal_free(terminal)
    }

    private static func newTerminal(_ size: RexSize) -> GhosttyTerminal {
        var terminal: GhosttyTerminal?
        let result = ghostty_terminal_new(nil, &terminal, UInt16(clamping: max(size.columns, 1)), UInt16(clamping: max(size.rows, 1)))
        guard result == GHOSTTY_SUCCESS, let terminal else { fatalError("No memory for a terminal") }
        return terminal
    }

    /// Options and callbacks belong to one terminal, and a snapshot brings a new one.
    private func configure() {
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque())
        // Pictures are not drawn, so programs should not believe they are.
        var noImages: UInt64 = 0
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &noImages)

        var lines = Self.scrollbackLines, bytes = Self.scrollbackBytes
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &lines)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes)

        let reply: GhosttyTerminalWritePtyFn = { _, context, bytes, count in
            guard let context, let bytes else { return }
            let data = Data(bytes: bytes, count: count)
            Emulator.with(context) { $0.onReply?(data) }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_WRITE_PTY, unsafeBitCast(reply, to: UnsafeRawPointer.self))
        let bell: GhosttyTerminalBellFn = { _, context in
            guard let context else { return }
            Emulator.with(context) { $0.onBell?() }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_BELL, unsafeBitCast(bell, to: UnsafeRawPointer.self))
        let hold: GhosttyTerminalRenderHoldFn = { _, context, held in
            guard let context else { return }
            Emulator.with(context) { $0.holdStarted = held ? .now : nil }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_RENDER_HOLD, unsafeBitCast(hold, to: UnsafeRawPointer.self))
        // Reading the clipboard is never answered.
        let copy: GhosttyTerminalClipboardWriteFn = { _, context, write in
            guard let context, let write else { return }
            let contents = UnsafeBufferPointer(start: write.pointee.contents, count: write.pointee.contents_len)
            let text = contents.first { string($0.mime).hasPrefix("text/plain") && $0.data.len <= Emulator.maxOfferedBytes }.map { string($0.data) }
            var answer = GhosttyClipboardWriteReply()
            answer.size = MemoryLayout<GhosttyClipboardWriteReply>.size
            answer.result = text == nil ? GHOSTTY_CLIPBOARD_WRITE_RESULT_UNSUPPORTED : GHOSTTY_CLIPBOARD_WRITE_RESULT_DENIED
            if let text, !text.isEmpty { Emulator.with(context) { $0.onCopy?(text) } }
            write.pointee.reply(write, &answer)
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE, unsafeBitCast(copy, to: UnsafeRawPointer.self))
        applyColors()
    }

    private nonisolated static func with(_ context: UnsafeMutableRawPointer, _ body: @MainActor (Emulator) -> Void) {
        let emulator = Unmanaged<Emulator>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated { body(emulator) }
    }

    private func applyColors() {
        func set(_ option: GhosttyTerminalOption, _ hex: String?, or standard: RGB?) {
            if var color = hex.flatMap(Self.color) ?? standard {
                ghostty_terminal_set(terminal, option, &color)
            } else {
                ghostty_terminal_set(terminal, option, nil)
            }
        }
        set(GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, theme?.foreground, or: Self.defaultForeground)
        set(GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, theme?.background, or: Self.defaultBackground)
        set(GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, theme?.cursor, or: nil)
        var colors = [RGB](repeating: RGB(), count: 256)
        ghostty_color_palette_default(&colors)
        for entry in theme?.palette ?? [] {
            var index: UInt8 = 0, color = RGB()
            if ghostty_color_parse_palette_entry(entry, entry.utf8.count, &index, &color) == GHOSTTY_SUCCESS {
                colors[Int(index)] = color
            }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, colors)
    }

    static func color(_ hex: String) -> RGB? {
        var color = RGB()
        return ghostty_color_parse(hex, hex.utf8.count, &color) == GHOSTTY_SUCCESS ? color : nil
    }

    // MARK: Output

    func startOver() {
        ghostty_terminal_free(terminal)
        terminal = Self.newTerminal(size)
        snapshot = nil
        holdStarted = nil
        theme = nil
        configure()
        resizeTerminal()
    }

    /// Starts over with what follows: a snapshot, up to `resized`.
    func expectSnapshot() { snapshot = Data() }

    func feed(_ data: Data) {
        guard snapshot == nil else {
            snapshot?.append(data)
            return
        }
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            ghostty_terminal_vt_write(terminal, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
    }

    /// The size the program draws for from here on. False when the snapshot before it could not be read.
    @discardableResult
    func resized(_ size: RexSize) -> Bool {
        let readable = restoreSnapshot(size)
        guard size != self.size || !readable else { return readable }
        self.size = size
        resizeTerminal()
        return readable
    }

    private func resizeTerminal() {
        ghostty_terminal_resize(terminal, UInt16(clamping: max(size.columns, 1)), UInt16(clamping: max(size.rows, 1)),
                                cellPixels.width, cellPixels.height)
    }

    private func restoreSnapshot(_ size: RexSize) -> Bool {
        guard let data = snapshot else { return true }
        snapshot = nil
        holdStarted = nil
        var restored: GhosttyTerminal?
        var used = 0
        let result = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var decoder: GhosttySnapshotDecoder?
            ghostty_snapshot_decoder_new_buf(nil, &decoder, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
            defer { ghostty_snapshot_decoder_free(decoder) }
            let result = ghostty_snapshot_decoder_decode(decoder, &restored)
            ghostty_snapshot_decoder_get(decoder, GHOSTTY_SNAPSHOT_DECODER_DATA_SOURCE_OFFSET, &used)
            return result
        }
        ghostty_terminal_free(terminal)
        guard result == GHOSTTY_SUCCESS, let restored else {
            terminal = Self.newTerminal(size)
            configure()
            return false
        }
        terminal = restored
        var columns: UInt16 = 0, rows: UInt16 = 0
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_COLS, &columns)
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ROWS, &rows)
        self.size = RexSize(columns: Int(columns), rows: Int(rows))
        configure()
        feed(data.dropFirst(used))
        return true
    }

    func apply(_ theme: RexTheme) {
        self.theme = theme
        applyColors()
    }

    func setCellPixels(width: Double, height: Double) {
        let new = (width: UInt32(max(width.rounded(), 1)), height: UInt32(max(height.rounded(), 1)))
        guard new != cellPixels else { return }
        cellPixels = new
        resizeTerminal()
    }

    // MARK: Drawing

    /// The program asked to wait with drawing until its picture is complete. It gets a second at most.
    var isHeld: Bool { holdStarted.map { $0.duration(to: .now) < .seconds(1) } ?? false }

    /// Brings `rows` and `cursor` up to date and tells what to draw again.
    func update() -> Change {
        guard ghostty_render_state_update(render, terminal) == GHOSTTY_SUCCESS else { return .none }
        var dirty = GHOSTTY_RENDER_STATE_DIRTY_FALSE
        ghostty_render_state_get(render, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty)
        let oldCursor = cursor
        readCursor()
        var changed = IndexSet()
        if oldCursor != cursor { changed.formUnion(IndexSet([oldCursor?.row, cursor?.row].compactMap(\.self))) }
        guard dirty != GHOSTTY_RENDER_STATE_DIRTY_FALSE else { return changed.isEmpty ? .none : .rows(changed) }
        if dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL { readColors() }
        ghostty_render_state_get(render, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &rowIterator)
        var y: UInt16 = 0
        var count = 0
        if dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL {
            while ghostty_render_state_row_iterator_next(rowIterator) {
                store(readRow(), at: count)
                count += 1
            }
            rows.removeLast(max(rows.count - count, 0))
        } else {
            while ghostty_render_state_row_iterator_next_dirty(rowIterator, &y) {
                store(readRow(), at: Int(y))
                changed.insert(Int(y))
            }
        }
        ghostty_render_state_clean(render)
        return dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL ? .all : .rows(changed)
    }

    private func store(_ row: Row, at index: Int) {
        while rows.count <= index { rows.append(Row()) }
        rows[index] = row
    }

    private func readColors() {
        var colors = GhosttyRenderStateColors()
        colors.size = MemoryLayout<GhosttyRenderStateColors>.size
        guard ghostty_render_state_get(render, GHOSTTY_RENDER_STATE_DATA_COLORS, &colors) == GHOSTTY_SUCCESS else { return }
        background = colors.background
        foreground = colors.foreground
        cursorColor = colors.cursor_has_value ? colors.cursor : nil
        palette = withUnsafeBytes(of: colors.palette) { Array($0.bindMemory(to: RGB.self)) }
    }

    private func readCursor() {
        var state = GhosttyRenderStateCursor()
        state.size = MemoryLayout<GhosttyRenderStateCursor>.size
        guard ghostty_render_state_get(render, GHOSTTY_RENDER_STATE_DATA_CURSOR, &state) == GHOSTTY_SUCCESS,
              state.visible, state.viewport_has_value else {
            cursor = nil
            return
        }
        let shape: Cursor.Shape = switch state.visual_style {
        case GHOSTTY_CURSOR_STYLE_BAR: .bar
        case GHOSTTY_CURSOR_STYLE_UNDERLINE: .underline
        default: .block
        }
        cursor = Cursor(column: Int(state.viewport_x) - (state.wide_tail ? 1 : 0), row: Int(state.viewport_y), shape: shape,
                        width: state.wide_tail ? 2 : 1)
    }

    private func readRow() -> Row {
        var row = Row()
        row.cells.reserveCapacity(size.columns)
        var raw: GhosttyRow = 0
        ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_RAW, &raw)
        ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP, &row.wraps)
        var selection = GhosttyRenderStateRowSelection()
        selection.size = MemoryLayout<GhosttyRenderStateRowSelection>.size
        if ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS,
           selection.start_x <= selection.end_x {
            row.selection = Int(selection.start_x)...Int(selection.end_x)
        }
        ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cellIterator)
        while ghostty_render_state_row_cells_next(cellIterator) { row.cells.append(readCell()) }
        return row
    }

    private func readCell() -> Cell {
        var cell = Cell()
        var raw: GhosttyCell = 0
        ghostty_render_state_row_cells_get(cellIterator, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw)
        guard raw != 0 else { return cell }
        var wide = GHOSTTY_CELL_WIDE_NARROW, hasText = false, tag = GHOSTTY_CELL_CONTENT_CODEPOINT
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_TEXT, &hasText)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag)
        if wide == GHOSTTY_CELL_WIDE_WIDE { cell.width = 2 }
        if hasText, wide == GHOSTTY_CELL_WIDE_NARROW || wide == GHOSTTY_CELL_WIDE_WIDE {
            cell.text = tag == GHOSTTY_CELL_CONTENT_CODEPOINT ? codepoint(raw) : grapheme()
        }
        var color = RGB()
        if ghostty_render_state_row_cells_get(cellIterator, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &color) == GHOSTTY_SUCCESS {
            cell.background = color
        }
        var styled = false
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_STYLING, &styled)
        guard styled else { return cell }
        if ghostty_render_state_row_cells_get(cellIterator, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &color) == GHOSTTY_SUCCESS {
            cell.foreground = color
        }
        var style = GhosttyStyle()
        ghostty_render_state_row_cells_get(cellIterator, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style)
        cell.style = Style(rawValue: style.flags & 0xFF)
        cell.underline = Underline(rawValue: (style.flags >> 8) & 7) ?? .single
        switch UInt32(style.underline_color.tag) {
        case UInt32(GHOSTTY_STYLE_COLOR_RGB.rawValue): cell.underlineColor = style.underline_color.value.rgb
        case UInt32(GHOSTTY_STYLE_COLOR_PALETTE.rawValue): cell.underlineColor = palette[Int(style.underline_color.value.palette)]
        default: break
        }
        return cell
    }

    private func codepoint(_ cell: GhosttyCell) -> String {
        var value: UInt32 = 0
        ghostty_cell_get(cell, GHOSTTY_CELL_DATA_CODEPOINT, &value)
        return Unicode.Scalar(value).map { String(Character($0)) } ?? ""
    }

    private func grapheme() -> String {
        var bytes = [UInt8](repeating: 0, count: 128)
        return bytes.withUnsafeMutableBufferPointer { pointer in
            var buffer = GhosttyBuffer(ptr: pointer.baseAddress, cap: pointer.count, len: 0)
            let result = ghostty_render_state_row_cells_get(cellIterator, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_UTF8, &buffer)
            return result == GHOSTTY_SUCCESS ? String(decoding: pointer.prefix(buffer.len), as: UTF8.self) : "\u{FFFD}"
        }
    }

    // MARK: Scrolling

    /// All rows with the scrollback, and the row at the top of the visible part.
    var scroll: (total: Int, top: Int) {
        var bar = GhosttyTerminalScrollbar()
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
        return (Int(bar.total), Int(bar.offset))
    }

    /// Bytes the screen and its scrollback take.
    var memory: Int {
        var usage = GhosttyTerminalMemoryUsage()
        usage.size = MemoryLayout<GhosttyTerminalMemoryUsage>.size
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MEMORY_USAGE, &usage)
        return Int(usage.primary_resident_bytes + usage.alternate_resident_bytes)
    }

    /// Shows the part that starts at `row`; the last rows follow new output.
    func scroll(to row: Int) {
        var target = GhosttyTerminalScrollViewport()
        if row >= scroll.total - size.rows {
            target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
        } else {
            target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW
            target.value.row = max(row, 0)
        }
        ghostty_terminal_scroll_viewport(terminal, target)
    }

    var isAlternateScreen: Bool {
        var screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen)
        return screen == GHOSTTY_TERMINAL_SCREEN_ALTERNATE
    }

    var tracksMouse: Bool {
        var tracking = false
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &tracking)
        return tracking
    }

    /// The program scrolls itself, so moving a finger goes to it.
    var scrollsInProgram: Bool { isAlternateScreen || tracksMouse }

    // MARK: Input

    private var hasKittyKeyboard: Bool {
        var flags: UInt8 = 0
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_KITTY_KEYBOARD_FLAGS, &flags)
        return flags != 0
    }

    func isOn(mode: UInt16) -> Bool {
        var config = GhosttyTerminalModeConfig(mode: mode & 0x7FFF, value: false)
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MODE, &config)
        return config.value
    }

    /// The bytes for a key, as the program asked to get them.
    func encode(_ key: TerminalKey) -> String {
        // The library follows the "fixterms" proposal here; shells and vim expect what every other terminal sends.
        if key.text == "[", key.modifiers == .control, !hasKittyKeyboard { return "\u{1b}" }
        var event: GhosttyKeyEvent?
        ghostty_key_event_new(nil, &event)
        defer { ghostty_key_event_free(event) }
        ghostty_key_encoder_set_from_terminal(keyEncoder, terminal)
        // Text the option key makes is typed as text; an alt key press is meant as alt.
        var optionIsAlt = GHOSTTY_OPTION_AS_ALT_TRUE
        ghostty_key_encoder_set(keyEncoder, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &optionIsAlt)
        ghostty_key_event_set_action(event, GHOSTTY_KEY_ACTION_PRESS)
        ghostty_key_event_set_key(event, key.code)
        ghostty_key_event_set_mods(event, key.modifiers.rawValue)
        if let scalar = key.text.lowercased().unicodeScalars.first { ghostty_key_event_set_unshifted_codepoint(event, scalar.value) }
        return Array(key.text.utf8).withUnsafeBufferPointer { text in
            ghostty_key_event_set_utf8(event, GhosttyString(ptr: text.baseAddress, len: text.count))
            return Self.collect { ghostty_key_encoder_encode(keyEncoder, event, $0, $1, $2) }
        }
    }

    /// False when the program would run the text's lines at once.
    func canPasteUnasked(_ text: String) -> Bool {
        isOn(mode: 2004) || ghostty_paste_is_safe(text, text.utf8.count)
    }

    /// The library makes control characters harmless, also an end marker inside the text, but not the C1 ones.
    func encodePaste(_ text: String) -> String {
        let bracketed = isOn(mode: 2004)
        var text = String(String.UnicodeScalarView(text.unicodeScalars.map { (0x80...0x9F).contains($0.value) ? " " : $0 }))
        // Each of the two would become a Return.
        if !bracketed { text = text.replacing("\r\n", with: "\n") }
        var bytes = text.utf8.map { CChar(bitPattern: $0) }
        return Self.collect(capacity: bytes.count + 16) { ghostty_paste_encode(&bytes, bytes.count, bracketed, $0, $1, $2) }
    }

    /// One step of the wheel at a cell, or arrow keys for a full-screen program without mouse support.
    func encodeWheel(up: Bool, at position: Position) -> String {
        guard tracksMouse else { return encode(TerminalKey(up ? .arrowUp : .arrowDown)) }
        return encodeMouse(up ? GHOSTTY_MOUSE_BUTTON_FOUR : GHOSTTY_MOUSE_BUTTON_FIVE, GHOSTTY_MOUSE_ACTION_PRESS, at: position)
    }

    func encodeClick(at position: Position) -> String {
        guard tracksMouse else { return "" }
        return encodeMouse(GHOSTTY_MOUSE_BUTTON_LEFT, GHOSTTY_MOUSE_ACTION_PRESS, at: position)
            + encodeMouse(GHOSTTY_MOUSE_BUTTON_LEFT, GHOSTTY_MOUSE_ACTION_RELEASE, at: position)
    }

    private func encodeMouse(_ button: GhosttyMouseButton, _ action: GhosttyMouseAction, at position: Position) -> String {
        var event: GhosttyMouseEvent?
        ghostty_mouse_event_new(nil, &event)
        defer { ghostty_mouse_event_free(event) }
        ghostty_mouse_encoder_set_from_terminal(mouseEncoder, terminal)
        var area = GhosttyMouseEncoderSize()
        area.size = MemoryLayout<GhosttyMouseEncoderSize>.size
        area.cell_width = cellPixels.width
        area.cell_height = cellPixels.height
        area.screen_width = cellPixels.width * UInt32(size.columns)
        area.screen_height = cellPixels.height * UInt32(size.rows)
        ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &area)
        ghostty_mouse_event_set_button(event, button)
        ghostty_mouse_event_set_action(event, action)
        ghostty_mouse_event_set_position(event, GhosttyMousePosition(
            x: (Float(position.column) + 0.5) * Float(cellPixels.width), y: (Float(position.row) + 0.5) * Float(cellPixels.height)))
        return Self.collect { ghostty_mouse_encoder_encode(mouseEncoder, event, $0, $1, $2) }
    }

    private static func collect(capacity: Int = 128,
                                _ body: (UnsafeMutablePointer<UInt8>?, Int, UnsafeMutablePointer<Int>) -> GhosttyResult) -> String {
        var bytes = [UInt8](repeating: 0, count: capacity)
        var count = 0
        var result = bytes.withUnsafeMutableBufferPointer { body($0.baseAddress, $0.count, &count) }
        if result == GHOSTTY_OUT_OF_SPACE {
            bytes = [UInt8](repeating: 0, count: count)
            result = bytes.withUnsafeMutableBufferPointer { body($0.baseAddress, $0.count, &count) }
        }
        return result == GHOSTTY_SUCCESS ? String(decoding: bytes.prefix(count), as: UTF8.self) : ""
    }

    // MARK: Selection

    var hasSelection: Bool { selection != nil }

    private var selection: GhosttySelection? {
        var selection = GhosttySelection()
        return ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS ? selection : nil
    }

    private func reference(_ position: Position) -> GhosttyGridRef? {
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_VIEWPORT
        point.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: min(max(position.column, 0), size.columns - 1)),
                                                        y: UInt32(clamping: min(max(position.row, 0), size.rows - 1)))
        var reference = GhosttyGridRef()
        return ghostty_terminal_grid_ref(terminal, point, &reference) == GHOSTTY_SUCCESS ? reference : nil
    }

    private func select(_ selection: GhosttySelection?) {
        guard var selection else {
            ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, nil)
            return
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
    }

    /// Selects the word at a cell, or the cell when it is blank.
    func selectWord(at position: Position) {
        guard let reference = reference(position) else { return }
        var options = GhosttyTerminalSelectWordOptions()
        options.size = MemoryLayout<GhosttyTerminalSelectWordOptions>.size
        options.ref = reference
        var word = GhosttySelection()
        let found = ghostty_terminal_select_word(terminal, &options, &word) == GHOSTTY_SUCCESS
        select(found ? word : GhosttySelection(start: reference, end: reference, rectangle: false))
    }

    func selectAll() {
        var all = GhosttySelection()
        if ghostty_terminal_select_all(terminal, &all) == GHOSTTY_SUCCESS { select(all) }
    }

    func clearSelection() { select(nil) }

    /// The selection's two ends from top to bottom, for `moveSelection`.
    private var orderedSelection: GhosttySelection? {
        guard var current = selection else { return nil }
        var ordered = GhosttySelection()
        guard ghostty_terminal_selection_ordered(terminal, &current, GHOSTTY_SELECTION_ORDER_FORWARD, &ordered) == GHOSTTY_SUCCESS
        else { return nil }
        return ordered
    }

    /// Moves one end to a cell. Returns the end the finger holds now: it changes when the ends pass each other.
    func moveSelection(_ end: SelectionEnd, to position: Position) -> SelectionEnd {
        guard var selection = orderedSelection, let target = reference(position) else { return end }
        // The end that stays goes first, so the order tells whether they passed.
        if end == .start { selection.start = selection.end }
        selection.end = target
        select(selection)
        var order = GHOSTTY_SELECTION_ORDER_FORWARD
        ghostty_terminal_selection_order(terminal, &selection, &order)
        if selectionIsOneCell { return end }
        return order == GHOSTTY_SELECTION_ORDER_FORWARD ? .end : .start
    }

    private var selectionIsOneCell: Bool {
        guard let ordered = orderedSelection else { return false }
        return ordered.start.node == ordered.end.node && ordered.start.x == ordered.end.x && ordered.start.y == ordered.end.y
    }

    /// Where the selection's ends are, relative to the visible part; rows outside it are negative or too large.
    var selectionEnds: (start: Position, end: Position)? {
        guard let ordered = orderedSelection else { return nil }
        let top = scroll.top
        func position(_ reference: GhosttyGridRef) -> Position? {
            var reference = reference, point = GhosttyPointCoordinate()
            guard ghostty_terminal_point_from_grid_ref(terminal, &reference, GHOSTTY_POINT_TAG_SCREEN, &point) == GHOSTTY_SUCCESS
            else { return nil }
            return Position(column: Int(point.x), row: Int(point.y) - top)
        }
        guard let start = position(ordered.start), let end = position(ordered.end) else { return nil }
        return (start, end)
    }

    var selectedText: String? {
        guard var selection else { return nil }
        var formatter: GhosttyFormatter?
        guard ghostty_formatter_terminal_new(nil, &formatter, terminal) == GHOSTTY_SUCCESS else { return nil }
        defer { ghostty_formatter_free(formatter) }
        var unwrap = true
        ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrap)
        ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, &selection)
        return Self.collect(capacity: 4096) { ghostty_formatter_format_buf(formatter, $0, $1, $2) }
    }

    // MARK: Links

    /// The web address at a cell: one the program marked as a link, or one written in the text, also across wrapped rows.
    func link(at position: Position) -> URL? {
        if let marked = markedLink(at: position) { return marked }
        guard rows.indices.contains(position.row), position.row < size.rows else { return nil }
        var first = position.row, last = position.row
        while first > 0, rows[first - 1].wraps { first -= 1 }
        while last + 1 < min(size.rows, rows.count), rows[last].wraps { last += 1 }
        var text = ""
        var tapped: String.Index?
        for row in first...last {
            var column = 0
            for cell in rows[row].cells {
                if row == position.row, column <= position.column { tapped = text.endIndex }
                // The second half of a wide character has no text and no place of its own.
                if !cell.text.isEmpty { text += cell.text } else if column == 0 || rows[row].cells[column - 1].width == 1 { text += " " }
                column += 1
            }
        }
        guard let tapped, tapped < text.endIndex else { return nil }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let matches = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        return matches.lazy.compactMap { match -> URL? in
            guard let range = Range(match.range, in: text), range.contains(tapped) else { return nil }
            return match.url.flatMap(Self.openable)
        }.first
    }

    private func markedLink(at position: Position) -> URL? {
        guard var reference = reference(position) else { return nil }
        let link = Self.collect(capacity: 512) { ghostty_grid_ref_hyperlink_uri(&reference, $0, $1, $2) }
        return URL(string: link).flatMap(Self.openable)
    }

    /// A program can print any address; only web pages and mail open.
    private static func openable(_ url: URL) -> URL? {
        ["http", "https", "mailto"].contains(url.scheme?.lowercased()) ? url : nil
    }

    /// The visible text, for VoiceOver.
    var visibleText: String {
        rows.prefix(size.rows).map { row in
            var line = row.cells.map { $0.text.isEmpty ? " " : $0.text }.joined()
            while line.last == " " { line.removeLast() }
            return line
        }.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }
}

private func string(_ value: GhosttyString) -> String {
    String(decoding: UnsafeBufferPointer(start: value.ptr, count: value.len), as: UTF8.self)
}

extension GhosttyColorRgb: @retroactive Equatable {
    public static func == (a: Self, b: Self) -> Bool { a.r == b.r && a.g == b.g && a.b == b.b }
}

/// A key press with its modifiers. `text` is what the key types without control or alt.
struct TerminalKey: Equatable {
    struct Modifiers: OptionSet {
        let rawValue: UInt16
        static let shift = Modifiers(rawValue: 1), control = Modifiers(rawValue: 2), alt = Modifiers(rawValue: 4)
    }

    enum Special: Equatable {
        case escape, tab, enter, backspace, delete, insert, home, end, pageUp, pageDown
        case arrowUp, arrowDown, arrowLeft, arrowRight
        case function(Int)
    }

    var code: GhosttyKey
    var text = ""
    var modifiers: Modifiers = []

    init(_ special: Special, _ modifiers: Modifiers = []) {
        code = switch special {
        case .escape: GHOSTTY_KEY_ESCAPE
        case .tab: GHOSTTY_KEY_TAB
        case .enter: GHOSTTY_KEY_ENTER
        case .backspace: GHOSTTY_KEY_BACKSPACE
        case .delete: GHOSTTY_KEY_DELETE
        case .insert: GHOSTTY_KEY_INSERT
        case .home: GHOSTTY_KEY_HOME
        case .end: GHOSTTY_KEY_END
        case .pageUp: GHOSTTY_KEY_PAGE_UP
        case .pageDown: GHOSTTY_KEY_PAGE_DOWN
        case .arrowUp: GHOSTTY_KEY_ARROW_UP
        case .arrowDown: GHOSTTY_KEY_ARROW_DOWN
        case .arrowLeft: GHOSTTY_KEY_ARROW_LEFT
        case .arrowRight: GHOSTTY_KEY_ARROW_RIGHT
        case .function(let number): GhosttyKey(rawValue: GHOSTTY_KEY_F1.rawValue + .init(number - 1))
        }
        self.modifiers = modifiers
    }

    init(_ text: String, _ modifiers: Modifiers) {
        self.text = text
        self.modifiers = modifiers
        code = GHOSTTY_KEY_UNIDENTIFIED
        guard let scalar = text.lowercased().unicodeScalars.first?.value else { return }
        switch scalar {
        case 0x61...0x7A: code = GhosttyKey(rawValue: GHOSTTY_KEY_A.rawValue + .init(scalar - 0x61))
        case 0x30...0x39: code = GhosttyKey(rawValue: GHOSTTY_KEY_DIGIT_0.rawValue + .init(scalar - 0x30))
        case 0x20: code = GHOSTTY_KEY_SPACE
        case 0x5B: code = GHOSTTY_KEY_BRACKET_LEFT
        case 0x5C: code = GHOSTTY_KEY_BACKSLASH
        case 0x5D: code = GHOSTTY_KEY_BRACKET_RIGHT
        case 0x2D: code = GHOSTTY_KEY_MINUS
        case 0x2F: code = GHOSTTY_KEY_SLASH
        default: break
        }
    }
}
