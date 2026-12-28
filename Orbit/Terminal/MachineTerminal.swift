import Foundation
import Observation

/// The emulator, as `MachineTerminal` needs it.
@MainActor
protocol TerminalScreen: AnyObject {
    /// An empty screen, for a new shell.
    func startOver()
    /// Forgets what it asks the user about the terminal it showed.
    func dropQuestions()
    func expectSnapshot()
    func feed(_ data: Data)
    /// False when the snapshot before it could not be read.
    func resized(_ size: RexSize) -> Bool
    func apply(_ theme: RexTheme)
}

/// Remembers per machine which terminal was open last.
struct LastTerminalStore {
    private static let key = "TerminalLastOpen"
    var defaults: UserDefaults = .standard

    subscript(machine: TerminalMachine.ID) -> RexBlockAddress? {
        get {
            guard let parts = (defaults.dictionary(forKey: Self.key)?[machine.uuidString] as? [String]), parts.count == 2 else { return nil }
            return RexBlockAddress(session: parts[0], block: parts[1])
        }
        nonmutating set {
            var all = defaults.dictionary(forKey: Self.key) ?? [:]
            all[machine.uuidString] = newValue.map { [$0.session, $0.block] }
            defaults.set(all, forKey: Self.key)
        }
    }
}

/// What the terminal screen of one machine shows. `run` connects and stays with the connection until it is cancelled.
@MainActor
@Observable
final class MachineTerminal {
    enum Phase: Equatable {
        case connecting
        case trust(SSHHostKey)
        /// The list of Rex sessions.
        case sessions
        case terminal
        /// The shell ended by itself.
        case ended
        case problem(TerminalProblem)
    }

    let machine: TerminalMachine
    let screen: any TerminalScreen
    private(set) var phase = Phase.connecting
    /// Counts the attempts to get a lost connection back; nil while it works. The last screen stays visible.
    private(set) var reconnecting: Int?
    /// Set when there is only a plain shell, with the reason.
    private(set) var plainReason: RexError?
    /// Nil until the first answer.
    private(set) var sessions: [RexSession]?
    private(set) var shown: RexBlockAddress?
    /// Typed while the connection is down; it is sent afterwards.
    private(set) var hasWaitingInput = false
    /// Input that may or may not have arrived, and what was typed after it. Only the user sends it again.
    private(set) var uncertain: [String] = []
    /// The same for terminals that are not shown; it waits there until they are opened.
    private(set) var unsent: [RexBlockAddress: [String]] = [:]
    /// Terminals that ended or were closed; nothing can wait for them.
    private var gone: Set<RexBlockAddress> = []
    private(set) var notice: String?
    private(set) var isBusy = false
    /// Counts the runs; a new value starts one.
    private(set) var attempt = 0

    private let makeHost: @MainActor (@escaping SSHConnection.HostKeyConfirmation) throws -> any TerminalHost
    private let last: LastTerminalStore
    private let retryDelay: Duration
    private let reloadPause: Duration
    private var host: (any TerminalHost)?
    private var source: (any TerminalSource)?
    /// Typed while the shown terminal opens.
    private var early = ""
    private var size = RexSize(columns: 80, rows: 24)
    private var reader: Task<Void, Never>?
    private var uncertainReader: Task<Void, Never>?
    private var resizing: Task<Void, Never>?
    private var pause: Task<Void, any Error>?
    private var loading: Task<Void, Never>?
    private var loadsAgain = false
    private var runs = 0
    private var question: CheckedContinuation<Bool, Never>?
    var hasNetwork: () -> Bool = { true }

    init(machine: TerminalMachine, screen: any TerminalScreen, last: LastTerminalStore = LastTerminalStore(),
         retryDelay: Duration = .seconds(1), reloadPause: Duration = .seconds(2),
         makeHost: @escaping @MainActor (@escaping SSHConnection.HostKeyConfirmation) throws -> any TerminalHost) {
        self.machine = machine
        self.screen = screen
        self.last = last
        self.retryDelay = retryDelay
        self.reloadPause = reloadPause
        self.makeHost = makeHost
    }

    var isPlain: Bool { plainReason != nil }

    /// The terminals of the shown session, in order of its windows.
    var tabs: [(address: RexBlockAddress, window: RexWindow, block: RexBlock)] {
        guard let session = sessions?.first(where: { $0.id == shown?.session }) else { return [] }
        return session.windows.flatMap { window in
            window.blocks.filter(\.isTerminal).map { (RexBlockAddress(session: session.id, block: $0.id), window, $0) }
        }
    }

    // MARK: Connection

    func run() async {
        runs += 1
        let run = runs
        letGo()
        answer(false)
        self.host = nil
        isBusy = false
        phase = .connecting
        reconnecting = nil
        let host: any TerminalHost
        do {
            host = try makeHost { [weak self] key in await self?.ask(about: key, in: run) ?? false }
        } catch {
            return fail(error)
        }
        self.host = host
        await withTaskCancellationHandler {
            await follow(host)
        } onCancel: {
            Task { await host.leave() }
        }
        // Whatever ended the run, nothing of it stays. Letting go can take a while without a connection.
        Task { await host.leave() }
        // A new run may have started already.
        guard run == runs else { return }
        letGo()
        answer(false)
        self.host = nil
    }

    func retry() { attempt += 1 }

    private func follow(_ host: any TerminalHost) async {
        do {
            plainReason = try await host.connect()
            guard !Task.isCancelled else { return }
            if isPlain {
                await openShell()
            } else {
                try await openLastOrList(host)
            }
        } catch {
            if !Task.isCancelled { fail(error) }
            return
        }
        guard !isPlain else {
            // The shell's reader notices a drop; the run only has to last.
            while !Task.isCancelled, !isStopped { try? await Task.sleep(for: .seconds(3600)) }
            return
        }
        for await update in host.updates {
            switch update {
            case .state(.online):
                reconnecting = nil
                hasWaitingInput = false
                reload()
            case .state(.reconnecting(let attempt)): reconnecting = attempt
            case .state(.failed(.ssh(let error))): return fail(error)
            case .state(.failed(.rex(let error))): return fail(error)
            case .state: break
            case .sessionsChanged: reload()
            }
        }
    }

    private var isStopped: Bool { if case .problem = phase { true } else { false } }

    private func fail(_ error: any Error) {
        letGo()
        reconnecting = nil
        phase = .problem(TerminalProblem(error, machine: machine, hasNetwork: hasNetwork()))
    }

    /// Call when the app comes back to the foreground.
    func wake() {
        pause?.cancel()
        guard let host else { return }
        Task { await host.wake() }
    }

    private func ask(about key: SSHHostKey, in run: Int) async -> Bool {
        guard run == runs else { return false }
        answer(false)
        phase = .trust(key)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { question = $0 }
        } onCancel: {
            Task { @MainActor in self.answer(false) }
        }
    }

    func answer(_ trusted: Bool) {
        guard let question else { return }
        self.question = nil
        if trusted { phase = .connecting }
        question.resume(returning: trusted)
    }

    // MARK: Sessions

    private func openLastOrList(_ host: any TerminalHost) async throws {
        let sessions = try await host.sessions()
        self.sessions = sessions
        if let address = shown ?? last[machine.id], Self.contains(sessions, address) {
            await open(address)
        } else {
            show(nil)
            phase = .sessions
        }
    }

    private static func contains(_ sessions: [RexSession], _ address: RexBlockAddress) -> Bool {
        sessions.contains { $0.id == address.session && $0.windows.contains { $0.blocks.contains { $0.id == address.block && $0.isTerminal } } }
    }

    /// Programs change their titles all the time, so the list is read at most every other second.
    private func reload() {
        loadsAgain = true
        guard loading == nil else { return }
        loading = Task {
            while loadsAgain, let host {
                loadsAgain = false
                if let sessions = try? await host.sessions() { self.sessions = sessions }
                try? await Task.sleep(for: reloadPause)
            }
            loading = nil
        }
    }

    /// Changes the shown terminal. Text that did not arrive at the old one stays with it.
    private func show(_ address: RexBlockAddress?) {
        guard shown != address else { return }
        if let shown, !uncertain.isEmpty { keep(uncertain, for: shown) }
        shown = address
        uncertain = address.flatMap { unsent.removeValue(forKey: $0) } ?? []
        screen.dropQuestions()
        screen.startOver()
    }

    private func keep(_ texts: [String], for address: RexBlockAddress) {
        guard !gone.contains(address) else { return }
        unsent[address, default: []] += texts
        notice = "Text you typed may not have arrived in the terminal you left. It waits there."
    }

    func showSessions() {
        letGo()
        notice = nil
        show(nil)
        last[machine.id] = nil
        phase = .sessions
        reload()
    }

    func open(_ address: RexBlockAddress) async {
        guard let host, !isBusy else { return }
        let run = runs
        isBusy = true
        defer { if run == runs { isBusy = false } }
        letGo()
        notice = nil
        gone.remove(address)
        show(address)
        phase = .terminal
        do {
            let size = size
            let source = try await host.attach(address, size: size)
            guard shown == address, self.host != nil, run == runs else {
                Task { await source.detach() }
                return
            }
            last[machine.id] = address
            read(source, openedWith: size)
        } catch {
            guard shown == address, self.host != nil, run == runs, !Task.isCancelled else { return }
            if !early.isEmpty { uncertain.append(early) }
            early = ""
            show(nil)
            phase = .sessions
            notice = "The terminal could not be opened. \((error as? RexError)?.localizedDescription ?? "")"
        }
    }

    /// Goes to the next or previous terminal of the session.
    func step(_ offset: Int) {
        let tabs = tabs
        guard let index = tabs.firstIndex(where: { $0.address == shown }), tabs.indices.contains(index + offset) else { return }
        Task { await open(tabs[index + offset].address) }
    }

    private func forget(_ addresses: Set<RexBlockAddress>) {
        gone.formUnion(addresses)
        for address in addresses where unsent.removeValue(forKey: address) != nil { notice = nil }
    }

    func createSession() async {
        await act("The session could not be created.") { host in
            let address = try await host.createSession()
            self.sessions = try await host.sessions()
            return address
        }
    }

    func closeSession(_ id: RexSession.ID) async {
        await act("The session could not be closed.") { host in
            var closed = Set(self.sessions?.first { $0.id == id }?.windows.flatMap(\.blocks).map { RexBlockAddress(session: id, block: $0.id) } ?? [])
            if let shown = self.shown, shown.session == id {
                closed.insert(shown)
                self.showSessions()
                self.notice = nil
            }
            try await host.closeSession(id)
            self.forget(closed)
            self.sessions = try await host.sessions()
            return nil
        }
    }

    func closeBlock(_ address: RexBlockAddress) async {
        await act("The terminal could not be closed.") { host in
            if self.shown == address {
                self.showSessions()
                self.notice = nil
            }
            try await host.closeBlock(address)
            self.forget([address])
            self.sessions = try await host.sessions()
            return nil
        }
    }

    private func act(_ failure: String, _ action: (any TerminalHost) async throws -> RexBlockAddress?) async {
        guard let host, !isBusy else { return }
        let run = runs
        isBusy = true
        notice = nil
        var address: RexBlockAddress?
        do {
            address = try await action(host)
        } catch {
            guard run == runs else { return }
            notice = "\(failure) \((error as? RexError)?.localizedDescription ?? "")"
        }
        guard run == runs else { return }
        isBusy = false
        if let address { await open(address) }
    }

    // MARK: The open terminal

    /// Forgets the open terminal without waiting for the machine.
    private func letGo() {
        reader?.cancel()
        reader = nil
        uncertainReader = nil
        resizing?.cancel()
        hasWaitingInput = false
        if !early.isEmpty { uncertain.append(early) }
        early = ""
        if let source { Task { await source.detach() } }
        source = nil
    }

    private func read(_ source: any TerminalSource, openedWith size: RexSize) {
        self.source = source
        if size != self.size { sendSize() }
        if !early.isEmpty { source.send(early) }
        early = ""
        // Not cancelled with the terminal: what could not be sent comes out at its end.
        uncertainReader = Task { [weak self, shown] in
            for await text in source.uncertainInput {
                guard let self else { return }
                if self.shown == shown { uncertain.append(text) } else if let shown { keep([text], for: shown) }
            }
        }
        reader = Task { [weak self] in
            var exited = false
            while !Task.isCancelled, let event = try? await source.next() {
                guard !Task.isCancelled else { return }
                if case .exited = event { exited = true }
                self?.take(event, from: source)
            }
            guard !Task.isCancelled else { return }
            self?.ended(source, exited: exited)
        }
    }

    private func take(_ event: RexTerminal.Event, from source: any TerminalSource) {
        switch event {
        case .reset: if source.isPlain { screen.startOver() } else { screen.expectSnapshot() }
        case .output(let data): screen.feed(data)
        case .resized(let size):
            if !screen.resized(size) { notice = "Orbit cannot read this Rex version’s screen. New output still shows." }
        case .theme(let theme): screen.apply(theme)
        case .exited: if !isPlain { notice = "The program ended." }
        }
    }

    private func ended(_ source: any TerminalSource, exited: Bool) {
        guard self.source === source else { return }
        self.source = nil
        reader = nil
        Task { await source.detach() }
        if !isPlain {
            // With a failed connection the run itself says why.
            guard reconnecting == nil, host != nil else { return }
            let isLost = !uncertain.isEmpty
            if let shown { forget([shown]) }
            show(nil)
            phase = .sessions
            notice = isLost ? "The terminal was closed, and with it the text that may not have arrived." : "The terminal was closed."
            reload()
        } else if exited {
            phase = .ended
        } else {
            reader = Task { await reopenShell() }
        }
    }

    func openShell() async {
        guard let host, !isBusy else { return }
        let run = runs
        isBusy = true
        defer { if run == runs { isBusy = false } }
        do {
            let size = size
            let source = try await host.shell(size: size)
            guard run == runs else { return await source.detach() }
            screen.startOver()
            _ = screen.resized(size)
            phase = .terminal
            read(source, openedWith: size)
        } catch {
            if run == runs, !Task.isCancelled { fail(error) }
        }
    }

    private func reopenShell() async {
        guard let host else { return }
        for attempt in 1... {
            reconnecting = attempt
            do {
                let size = size
                let source = try await host.shell(size: size)
                guard !Task.isCancelled else { return await source.detach() }
                reconnecting = nil
                // Leaves what the old shell's program had switched on, and keeps its last lines.
                screen.feed(Data("\u{1b}[?1049l\u{1b}[?1000;1002;1003;1004;1006;2004l\u{1b}[!p\r\n".utf8))
                _ = screen.resized(size)
                notice = "The connection dropped, so this is a new shell."
                return read(source, openedWith: size)
            } catch let error as SSHError where error.needsUser {
                if !Task.isCancelled { fail(error) }
                return
            } catch {
                let pause = Task { [retryDelay] in try await Task.sleep(for: retryDelay * min(1 << min(attempt - 1, 4), 15)) }
                self.pause = pause
                await withTaskCancellationHandler { try? await pause.value } onCancel: { pause.cancel() }
                if Task.isCancelled { return }
            }
        }
    }

    // MARK: Input

    func send(_ text: String) {
        guard !text.isEmpty else { return }
        // The rest of a line must not arrive without its start, and a new shell gets nothing meant for the old one.
        if !uncertain.isEmpty || (isPlain && reconnecting != nil) { return uncertain.append(text) }
        guard let source else {
            if phase == .terminal || (phase == .ended && isBusy) { early += text }
            return
        }
        source.send(text)
        if reconnecting != nil { hasWaitingInput = true }
    }

    /// The program's emulator answers, for a plain source only: Rex has answered already.
    func reply(_ data: Data) {
        guard let source, source.isPlain else { return }
        source.send(String(decoding: data, as: UTF8.self))
    }

    /// After a shell has ended, input goes nowhere until the user asks for a new one.
    var takesInput: Bool { phase != .ended || isBusy }

    func refusePaste(_ text: String) {
        notice = "This text is too long to paste (\(Int64(text.utf8.count).formatted(.byteCount(style: .file)))). Up to \(Int64(Self.longestPaste).formatted(.byteCount(style: .file))) fit."
    }

    static let longestPaste = 1_000_000

    func resendUncertain() {
        guard reconnecting == nil, source != nil else { return }
        let text = uncertain.joined()
        discardUncertain()
        send(text)
    }

    func discardUncertain() {
        uncertain = []
        source?.takeInputAgain()
    }

    func dismissNotice() { notice = nil }

    /// The rows and columns that fit now. Turning the phone or opening the keyboard gives many; the last one counts.
    func fit(_ size: RexSize) {
        guard size != self.size else { return }
        self.size = size
        sendSize()
    }

    private func sendSize() {
        let size = size
        resizing?.cancel()
        resizing = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, let source else { return }
            if source.isPlain { _ = screen.resized(size) }
            await source.resize(size)
        }
    }
}
