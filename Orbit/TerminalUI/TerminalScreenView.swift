import SwiftUI

/// A machine's terminal, full screen: set up first if needed, then its sessions or its shell.
struct TerminalFlow: View {
    let machine: FleetMachine
    /// Of the screen below. A cover that once chose its own does not go back to the system's.
    let colorScheme: ColorScheme
    let access: TerminalAccess
    @State private var connection: TerminalMachine?
    @State private var editing = false
    /// A saved login starts anew, also when only the key on the machine changed.
    @State private var edits = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme

    init(machine: FleetMachine, colorScheme: ColorScheme, access: TerminalAccess = .current) {
        self.machine = machine
        self.colorScheme = colorScheme
        self.access = access
        _connection = State(initialValue: access.machines.machine(for: machine.id))
    }

    var body: some View {
        NavigationStack {
            if let connection {
                MachineTerminalView(connection: connection, name: machine.name, colorScheme: colorScheme, access: access, editLogin: { editing = true })
                    .id(connection)
                    .id(edits)
            } else {
                setup { dismiss() }
            }
        }
        // Over the terminal, which stays as it is when the user cancels.
        .fullScreenCover(isPresented: $editing) {
            NavigationStack { setup { editing = false } }
        }
    }

    private func setup(close: @escaping () -> Void) -> some View {
        TerminalSetupScreen(machine: machine, access: access, saved: connection) {
            connection = $0
            edits += 1
            editing = false
        }
        .background { theme.sheetFill.ignoresSafeArea() }
        .preferredColorScheme(colorScheme)
        .navigationTitle("Terminal on \(machine.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .tint(theme.primary)
            }
            .prefersVerticalBar()
        }
    }
}

/// Asks about a text and shows all of it: "yes" waits until its end has been on the screen.
private struct QuestionCard: View {
    let title: String
    let text: String
    let no: String
    let yes: String
    var canAccept = true
    /// Then "yes" waits a moment: a tap meant for what was there before must not take it.
    var comesUnasked = false
    let answer: (Bool) -> Void
    @State private var isReady = false
    /// The last row on the screen.
    @State private var bottomRow = -1
    @State private var hasShownEnd = false
    /// A long text, read in the background.
    @State private var read: (text: String, legible: LegibleText)?
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        let legible = legible
        let accepts = canAccept && hasShownEnd && (isReady || !comesUnasked)
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            Text(title)
                .font(.footnote)
                .opacity(0.8)
            if let legible {
                LegibleRows(rows: legible.rows, bottomRow: $bottomRow)
                    .onChange(of: bottomRow) { if bottomRow == legible.rows.count - 1 { hasShownEnd = true } }
                let below = legible.linesBelow(bottomRow)
                // First, because large text may cut off the rest.
                (Text(below == 0 ? "" : "\(below.formatted()) more below · ").fontWeight(.semibold)
                    + Text(legible.summary).foregroundStyle(.white.opacity(0.7)))
                    .font(.caption)
            } else {
                ProgressView().controlSize(.small)
            }
            HStack {
                Button(no) { answer(false) }.orbitHitTarget()
                Spacer()
                Button(yes) { answer(true) }
                    .fontWeight(.semibold)
                    .orbitHitTarget()
                    .disabled(!accepts)
                    .opacity(accepts ? 1 : 0.4)
            }
            .font(.subheadline)
        }
        .foregroundStyle(.white)
        .padding([.top, .horizontal], OrbitSpacing.m)
        .orbitGlass(radius: theme.panelRadius)
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            isReady = true
        }
        .task(id: text) {
            guard text.utf8.count > Self.shortText else { return }
            let legible = await Task.detached { [text] in LegibleText(text) }.value
            if !Task.isCancelled { read = (text, legible) }
        }
    }

    private static let shortText = 5000

    private var legible: LegibleText? {
        if text.utf8.count <= Self.shortText { return LegibleText(text) }
        return read?.text == text ? read?.legible : nil
    }
}

/// As high as its text, up to a few lines; then it scrolls.
private struct LegibleRows: View {
    let rows: [String]
    @Binding var bottomRow: Int
    @State private var height = Self.maxHeight

    private static let maxHeight: CGFloat = 112

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { row in
                    Text(verbatim: LegibleText.leftToRight(rows[row]))
                        .onGeometryChange(for: Bool.self) { proxy in
                            proxy.bounds(of: .scrollView).map { $0.maxY >= proxy.size.height - 1 } ?? false
                        } action: { isShown in
                            bottomRow = isShown ? max(bottomRow, row) : min(bottomRow, row - 1)
                        }
                }
            }
            .font(.footnote.monospaced())
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = min($0, Self.maxHeight) }
        }
        .frame(height: height)
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicatorsFlash(onAppear: true)
    }
}

private struct MachineTerminalView: View {
    let name: String
    let colorScheme: ColorScheme
    let access: TerminalAccess
    let editLogin: () -> Void
    @State private var surface: TerminalSurface
    @State private var terminal: MachineTerminal
    @State private var closing: Closing?
    @State private var forgetsKey = false
    @AppStorage("TerminalFontSize") private var fontSize = Self.standardFontSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let standardFontSize = 12.0

    private enum Closing {
        case session(RexSession)
        case block(RexBlockAddress, String)

        var title: String {
            switch self {
            case .session(let session): "Close “\(session.name)”?"
            case .block(_, let name): "Close “\(name)”?"
            }
        }
    }

    init(connection: TerminalMachine, name: String, colorScheme: ColorScheme, access: TerminalAccess, editLogin: @escaping () -> Void) {
        self.name = name
        self.colorScheme = colorScheme
        self.access = access
        self.editLogin = editLogin
        let surface = TerminalSurface()
        _surface = State(initialValue: surface)
        let terminal = MachineTerminal(machine: connection, screen: surface, last: access.last) { confirm in
            try access.makeHost(connection, confirm)
        }
        terminal.hasNetwork = { NetworkState.shared.isOnline }
        _terminal = State(initialValue: terminal)
    }

    /// The dark ground of the terminal, not the lighter one of the lists.
    private var showsTerminal: Bool { terminal.phase == .terminal || terminal.phase == .ended }

    var body: some View {
        ZStack {
            ground.ignoresSafeArea()
            VStack(spacing: 0) {
                if hasSystemColumn {
                    context.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, OrbitSpacing.s).frame(height: 28)
                }
                TerminalSurfaceView(surface: surface, terminal: terminal, fontSize: $fontSize)
                    .padding(.horizontal, OrbitSpacing.xs)
                    .overlay(alignment: .top) {
                        VStack(spacing: OrbitSpacing.xs) {
                            connectionNote
                            offer
                        }
                        .padding([.top, .horizontal], OrbitSpacing.xs)
                        .environment(\.colorScheme, .dark)
                    }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showsTerminal {
                    VStack(spacing: 0) {
                        note.padding(.horizontal, OrbitSpacing.s)
                        VStack(spacing: OrbitSpacing.xs) {
                            riskyPaste
                            uncertain
                        }
                        .padding([.top, .horizontal], OrbitSpacing.xs)
                        if terminal.phase == .terminal { TerminalKeyBar(surface: surface) }
                    }
                    .environment(\.colorScheme, .dark)
                }
            }
            .opacity(showsTerminal ? 1 : 0)
            .accessibilityHidden(!showsTerminal)
            if !showsTerminal {
                state.transition(.opacity)
            }
            // Nothing of the screen may end up in the picture the app switcher keeps.
            if scenePhase != .active {
                ground.ignoresSafeArea()
                Image(systemName: "terminal").font(.largeTitle).foregroundStyle(.secondary)
            }
        }
        .animation(OrbitMotion.animation(reduceMotion: reduceMotion), value: terminal.phase)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .tint(showsTerminal ? .white : theme.accent)
        .preferredColorScheme(showsTerminal ? .dark : colorScheme)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .task(id: terminal.attempt) { await terminal.run() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { terminal.wake() } }
        .onChange(of: NetworkState.shared.isOnline) { _, online in if online { terminal.wake() } }
        .confirmationDialog(closing?.title ?? "", isPresented: Binding { closing != nil } set: { if !$0 { closing = nil } },
                            titleVisibility: .visible, presenting: closing) { closing in
            Button("Close and end its programs", role: .destructive) {
                Task {
                    switch closing {
                    case .session(let session): await terminal.closeSession(session.id)
                    case .block(let address, _): await terminal.closeBlock(address)
                    }
                }
            }
        } message: { _ in
            Text("Programs running in it on \(name) end. To only leave it, go back.")
        }
        .confirmationDialog("Forget the old key?", isPresented: $forgetsKey, titleVisibility: .visible) {
            Button("Forget old key", role: .destructive) {
                access.hostKeys.forget(address: terminal.machine.address, port: terminal.machine.port)
                terminal.retry()
            }
        } message: {
            Text("Only do this if you know why the machine has a new key. Orbit then asks you about the new fingerprint.")
        }
    }

    private var ground: Color { showsTerminal ? Color(surface.background) : theme.sheetFill }

    private var barTint: Color { showsTerminal ? .white : theme.primary }

    // MARK: Bar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .tint(barTint)
        }
        .prefersVerticalBar()
        if !hasSystemColumn {
            ToolbarItem(placement: .principal) { if showsTerminal, scenePhase == .active { context } }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Terminal", systemImage: "ellipsis") { menu }
                .tint(barTint)
        }
        .prefersVerticalBar()
    }

    /// The one line that says where the user is.
    private var context: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(!showsTerminal ? theme.tertiary : terminal.reconnecting == nil ? theme.ok : theme.warning)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(name).fontWeight(.semibold)
            if showsTerminal, let title = shownTitle {
                Text(title).opacity(0.65).truncationMode(.tail)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .foregroundStyle(showsTerminal ? .white : theme.primary)
        .accessibilityElement(children: .combine)
    }

    private var shownTitle: String? {
        if terminal.isPlain { return "Shell" }
        guard let tab = terminal.tabs.first(where: { $0.address == terminal.shown }) else { return nil }
        return tab.block.name(in: tab.window)
    }

    @ViewBuilder private var menu: some View {
        if terminal.phase == .terminal, !terminal.isPlain {
            let tabs = terminal.tabs
            Section("Terminals") {
                ForEach(tabs, id: \.address) { tab in
                    Button {
                        if tab.address != terminal.shown { Task { await terminal.open(tab.address) } }
                    } label: {
                        if tab.address == terminal.shown { Image(systemName: "checkmark") }
                        Text(tab.block.name(in: tab.window))
                        if let program = tab.block.program { Text(program.title) }
                    }
                }
                Button("All sessions", systemImage: "rectangle.stack") { terminal.showSessions() }
            }
        }
        if terminal.phase == .sessions {
            Button("New session", systemImage: "plus") { Task { await terminal.createSession() } }
        }
        if showsTerminal {
            ControlGroup("Text size") {
                Button("Smaller", systemImage: "textformat.size.smaller") { fontSize = TerminalFont.clamp(fontSize - 1) }
                Button("Standard", systemImage: "textformat.size") { fontSize = Self.standardFontSize }
                Button("Larger", systemImage: "textformat.size.larger") { fontSize = TerminalFont.clamp(fontSize + 1) }
            }
        }
        Button("Edit login…", systemImage: "person.badge.key") { editLogin() }
        if terminal.phase == .terminal, let shown = terminal.shown {
            Section {
                Button("Close terminal…", systemImage: "xmark.rectangle", role: .destructive) {
                    closing = .block(shown, shownTitle ?? "terminal")
                }
            }
        }
    }

    // MARK: Over the terminal

    /// Over the terminal, whose size must not change while the connection is away.
    @ViewBuilder private var connectionNote: some View {
        if let attempt = terminal.reconnecting {
            pill {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 0) {
                    Text(!NetworkState.shared.isOnline ? "Offline" : attempt > 3 ? "Still no answer. Is Tailscale on?" : "Reconnecting…")
                    if terminal.hasWaitingInput { Text("Your input waits and is sent then").font(.caption).opacity(0.7) }
                }
            }
        }
    }

    /// Any output can offer text for the clipboard, so it only gets there with a tap.
    @ViewBuilder private var offer: some View {
        if let offer = surface.offers.current {
            QuestionCard(title: "The program wants to copy this:", text: offer.text, no: "Dismiss", yes: "Copy", comesUnasked: true) {
                surface.answer(offer, copies: $0)
            }
            .id(offer.id)
        }
    }

    @ViewBuilder private var riskyPaste: some View {
        if let text = surface.riskyPaste {
            QuestionCard(title: "These lines can run at once:", text: text, no: "Cancel", yes: "Paste", canAccept: terminal.takesInput) {
                surface.answerRiskyPaste(text, pastes: $0)
            }
            .id(text)
        }
    }

    /// Below the terminal, so it hides no text.
    @ViewBuilder private var note: some View {
        if terminal.phase == .ended {
            pill {
                Text(terminal.isBusy ? "Opening a new shell…" : "The shell ended.")
                Spacer(minLength: 0)
                Button("New shell") { Task { await terminal.openShell() } }.fontWeight(.semibold).orbitHitTarget()
                    .disabled(terminal.isBusy)
            }
        } else if !terminal.uncertain.isEmpty {
            // Its card says enough.
        } else if let notice = terminal.notice {
            dismissable(notice) { terminal.dismissNotice() }
        } else if terminal.isPlain, !plainHintSeen {
            dismissable(terminal.plainReason == .notRunning ? "Rex is not running here. This shell ends with the connection."
                        : "No Rex on this machine. This shell ends with the connection.") { plainHintSeen = true }
        }
    }

    private func dismissable(_ text: String, dismiss: @escaping () -> Void) -> some View {
        pill {
            Text(text)
            Spacer(minLength: 0)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .orbitHitTarget()
        }
    }

    @State private var plainHintSeen = false

    private func pill(@ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: OrbitSpacing.xs, content: content)
            .font(.footnote)
            .foregroundStyle(.white)
            .padding(.leading, OrbitSpacing.m)
            .padding(.trailing, OrbitSpacing.s)
            .frame(minHeight: OrbitSpacing.minTarget)
            .orbitGlass(radius: 22)
    }

    @ViewBuilder private var uncertain: some View {
        if !terminal.uncertain.isEmpty {
            QuestionCard(title: "The connection dropped. This may not have arrived:", text: terminal.uncertain.joined(),
                         no: "Discard", yes: "Send again", canAccept: terminal.reconnecting == nil) {
                if $0 { terminal.resendUncertain() } else { terminal.discardUncertain() }
            }
        }
    }

    // MARK: Instead of the terminal

    @ViewBuilder private var state: some View {
        switch terminal.phase {
        case .connecting:
            VStack(spacing: OrbitSpacing.m) {
                ProgressView().controlSize(.large)
                Text("Connecting to \(name)…").foregroundStyle(theme.secondary)
            }
        case .trust(let key):
            centered { FingerprintCard(address: terminal.machine.address, key: key) { terminal.answer($0) } }
        case .problem(let problem):
            centered { ProblemCard(problem: problem, close: { dismiss() }, step: { step(problem.step) }) }
        case .sessions:
            SessionList(name: name, terminal: terminal) { closing = .session($0) }
        case .terminal, .ended: EmptyView()
        }
    }

    private func centered(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            content().padding(OrbitSpacing.m).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func step(_ step: TerminalProblem.Step) {
        switch step {
        case .retry: terminal.retry()
        case .setUp: editLogin()
        case .forgetKey: forgetsKey = true
        }
    }
}

private struct ProblemCard: View {
    let problem: TerminalProblem
    let close: () -> Void
    let step: () -> Void
    @Environment(\.orbitTheme) private var theme

    private var isStop: Bool { problem.step == .forgetKey }

    var body: some View {
        VStack(spacing: OrbitSpacing.m) {
            Image(systemName: isStop ? "exclamationmark.shield.fill" : problem.step == .setUp ? "key.slash" : "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(isStop ? theme.critical : theme.warning)
                .accessibilityHidden(true)
            Text(problem.title)
                .font(.title3.bold())
                .foregroundStyle(theme.primary)
                .accessibilityAddTraits(.isHeader)
            Text(problem.advice)
                .font(.subheadline)
                .foregroundStyle(theme.secondary)
            if let keys = problem.keys {
                Fingerprint(key: keys.known, title: "Known")
                Fingerprint(key: keys.offered, title: "Now")
            }
            VStack(spacing: OrbitSpacing.xs) {
                Button(action: isStop ? close : step) {
                    Text(isStop ? "Close" : problem.step == .setUp ? "Set up the login" : "Try again").frame(maxWidth: .infinity)
                }
                .orbitProminent()
                .controlSize(.large)
                if isStop {
                    Button("Forget old key…", role: .destructive, action: step).orbitHitTarget()
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(OrbitSpacing.l)
        .frame(maxWidth: 480)
        .orbitPanel(radius: theme.panelRadius)
    }
}

private struct SessionList: View {
    let name: String
    let terminal: MachineTerminal
    let close: (RexSession) -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OrbitSpacing.l) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.title2.bold())
                        .foregroundStyle(theme.primary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Sessions keep running when you leave")
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                }
                .padding(.leading, OrbitSpacing.xs)
                if let notice = terminal.notice { OrbitNote(text: notice) }
                if terminal.sessions?.isEmpty == true {
                    ContentUnavailableView("No sessions yet", systemImage: "rectangle.stack")
                        .padding(.top, 40)
                }
                ForEach(terminal.sessions ?? []) { session in
                    section(session)
                }
                Button { Task { await terminal.createSession() } } label: {
                    Label("New session", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .disabled(terminal.isBusy)
            .frame(maxWidth: 560)
            .padding(OrbitSpacing.m)
            .frame(maxWidth: .infinity)
        }
    }

    private func section(_ session: RexSession) -> some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xxs) {
            HStack {
                Text(session.name)
                    .font(.headline)
                    .foregroundStyle(theme.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu("More for \(session.name)", systemImage: "ellipsis") {
                    Button("Close session…", systemImage: "xmark.rectangle", role: .destructive) { close(session) }
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(theme.secondary)
                .orbitHitTarget()
            }
            .padding(.leading, OrbitSpacing.m)
            VStack(spacing: 0) {
                let blocks = session.windows.flatMap { window in window.blocks.map { (window, $0) } }
                ForEach(Array(blocks.enumerated()), id: \.element.1.id) { index, item in
                    if index > 0 { Divider().padding(.leading, OrbitSpacing.m + 34 + OrbitSpacing.s) }
                    row(session, item.0, item.1)
                }
            }
            .orbitPanel(radius: theme.panelRadius)
        }
    }

    private func row(_ session: RexSession, _ window: RexWindow, _ block: RexBlock) -> some View {
        Button { Task { await terminal.open(RexBlockAddress(session: session.id, block: block.id)) } } label: {
            HStack(spacing: OrbitSpacing.s) {
                Image(systemName: block.isTerminal ? "terminal" : "rectangle.dashed")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 34, height: 34)
                    .background(theme.primary.opacity(0.09), in: .rect(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(block.name(in: window))
                        .foregroundStyle(theme.primary)
                        .lineLimit(2)
                    let waits = terminal.unsent[RexBlockAddress(session: session.id, block: block.id)] != nil
                    if let note = waits ? "Text you typed waits here" : block.stateText ?? (window.isNamed ? window.label : nil) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(theme.secondary)
                    }
                }
                Spacer(minLength: OrbitSpacing.s)
                if let program = block.program { StatusDot(SetupStatus(program.title, program.tone)) }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(theme.primary)
            .padding(.horizontal, OrbitSpacing.m)
            .padding(.vertical, OrbitSpacing.xs)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!block.isTerminal || block.state != .available)
        .accessibilityElement(children: .combine)
    }
}

private extension RexSession {
    var name: String { label.isEmpty ? "Session" : label }
}

private extension RexWindow {
    /// Rex calls a window it got no name for "Window" and the start of its id.
    var isNamed: Bool { !label.isEmpty && label.wholeMatch(of: /Window [0-9a-f]{8}/) == nil }
    var name: String { isNamed ? label : "Terminal" }
}

private extension RexBlock {
    func name(in window: RexWindow) -> String { title ?? (label.isEmpty ? window.name : label) }

    var stateText: String? {
        switch state {
        case _ where !isTerminal: "Not a terminal"
        case .available: nil
        case .starting: "Starting…"
        case .unavailable(let reason): reason.isEmpty ? "Not available" : reason
        }
    }
}

private extension RexBlock.Program {
    var title: String {
        switch self {
        case .idle: "Idle"
        case .working: "Working"
        case .done: "Done"
        case .blocked: "Needs you"
        case .error: "Failed"
        }
    }

    var tone: OrbitTone {
        switch self {
        case .idle: .plain
        case .working: .accent
        case .done: .ok
        case .blocked: .warning
        case .error: .critical
        }
    }
}
