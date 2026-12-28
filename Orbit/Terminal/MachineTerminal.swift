import Foundation
import Observation

/// The emulator, as `MachineTerminal` needs it.
@MainActor
protocol TerminalScreen: AnyObject {
    /// An empty screen, for a new shell.
    func startOver()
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
    private(set) var notice: String?
    private(set) var isBusy = false
    /// Counts the runs; a new value starts one.
    private(set) var attempt = 0

    private let makeHost: @MainActor (@escaping SSHConnection.HostKeyConfirmation) throws -> any TerminalHost
    private let last: LastTerminalStore
    private let retryDelay: Duration
    private var host: (any TerminalHost)?
    private var source: (any TerminalSource)?
    private var size = RexSize(columns: 80, rows: 24)
    private var reader: Task<Void, Never>?
    private var uncertainReader: Task<Void, Never>?
    private var resizing: Task<Void, Never>?
    private var pause: Task<Void, any Error>?
    private var loading: Task<Void, Never>?
    private var question: CheckedContinuation<Bool, Never>?
    var hasNetwork: () -> Bool = { true }

    init(machine: TerminalMachine, screen: any TerminalScreen, last: LastTerminalStore = LastTerminalStore(),
         retryDelay: Duration = .seconds(1),
         makeHost: @escaping @MainActor (@escaping SSHConnection.HostKeyConfirmation) throws -> any TerminalHost) {
        self.machine = machine
        self.screen = screen
        self.last = last
        self.retryDelay = retryDelay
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
        phase = .connecting
        reconnecting = nil
        let host: any TerminalHost
        do {
            host = try makeHost { [weak self] key in await self?.ask(about: key) ?? false }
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
        letGo()
        answer(false)
        self.host = nil
        Task { await host.leave() }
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

    private func ask(about key: SSHHostKey) async -> Bool {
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
            phase = .sessions
        }
    }

    private static func contains(_ sessions: [RexSession], _ address: RexBlockAddress) -> Bool {
        sessions.contains { $0.id == address.session && $0.windows.contains { $0.blocks.contains { $0.id == address.block && $0.isTerminal } } }
    }

    /// Programs change their titles all the time, so the list is read at most every other second.
    private func reload() {
        guard loading == nil, let host else { return }
        loading = Task {
            if let sessions = try? await host.sessions(), !Task.isCancelled { self.sessions = sessions }
            try? await Task.sleep(for: .seconds(2))
            loading = nil
        }
    }

    func showSessions() {
        letGo()
        shown = nil
        uncertain = []
        last[machine.id] = nil
        phase = .sessions
        reload()
    }

    func open(_ address: RexBlockAddress) async {
        guard let host, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        letGo()
        notice = nil
        if shown != address { uncertain = [] }
        shown = address
        phase = .terminal
        do {
            let source = try await host.attach(address, size: size)
            guard shown == address, self.host != nil else {
                Task { await source.detach() }
                return
            }
            last[machine.id] = address
            read(source)
        } catch {
            guard shown == address, !Task.isCancelled else { return }
            shown = nil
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

    func createSession() async {
        await act("The session could not be created.") { host in
            let address = try await host.createSession()
            self.sessions = try await host.sessions()
            return address
        }
    }

    func closeSession(_ id: RexSession.ID) async {
        await act("The session could not be closed.") { host in
            if self.shown?.session == id { self.showSessions() }
            try await host.closeSession(id)
            self.sessions = try await host.sessions()
            return nil
        }
    }

    func closeBlock(_ address: RexBlockAddress) async {
        await act("The terminal could not be closed.") { host in
            if self.shown == address { self.showSessions() }
            try await host.closeBlock(address)
            self.sessions = try await host.sessions()
            return nil
        }
    }

    private func act(_ failure: String, _ action: (any TerminalHost) async throws -> RexBlockAddress?) async {
        guard let host, !isBusy else { return }
        isBusy = true
        notice = nil
        var address: RexBlockAddress?
        do {
            address = try await action(host)
        } catch {
            notice = "\(failure) \((error as? RexError)?.localizedDescription ?? "")"
        }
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
        if let source { Task { await source.detach() } }
        source = nil
    }

    private func read(_ source: any TerminalSource) {
        self.source = source
        // Not cancelled with the terminal: what could not be sent comes out at its end.
        uncertainReader = Task { [weak self, shown] in
            for await text in source.uncertainInput {
                guard let self, self.shown == shown else { return }
                uncertain.append(text)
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
        if !isPlain {
            // With a failed connection the run itself says why.
            guard reconnecting == nil, host != nil else { return }
            shown = nil
            phase = .sessions
            notice = "The terminal was closed."
            reload()
        } else if exited {
            phase = .ended
        } else {
            reader = Task { await reopenShell() }
        }
    }

    func openShell() async {
        guard let host else { return }
        do {
            let source = try await host.shell(size: size)
            screen.startOver()
            _ = screen.resized(size)
            phase = .terminal
            read(source)
        } catch {
            if !Task.isCancelled { fail(error) }
        }
    }

    private func reopenShell() async {
        guard let host else { return }
        for attempt in 1... {
            reconnecting = attempt
            do {
                let source = try await host.shell(size: size)
                guard !Task.isCancelled else { return await source.detach() }
                reconnecting = nil
                // Leaves what the old shell's program had switched on, and keeps its last lines.
                screen.feed(Data("\u{1b}[?1049l\u{1b}[?1000;1002;1003;1004;1006;2004l\u{1b}[!p\r\n".utf8))
                _ = screen.resized(size)
                notice = "The connection dropped, so this is a new shell."
                return read(source)
            } catch let error as SSHError where error.needsUser {
                return fail(error)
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
        guard let source else { return }
        source.send(text)
        if reconnecting != nil { hasWaitingInput = true }
    }

    /// The program's emulator answers, for a plain source only: Rex has answered already.
    func reply(_ data: Data) {
        guard let source, source.isPlain else { return }
        source.send(String(decoding: data, as: UTF8.self))
    }

    func resendUncertain() {
        guard reconnecting == nil, source != nil else { return }
        let text = uncertain.joined()
        uncertain = []
        send(text)
    }

    func discardUncertain() { uncertain = [] }
    func dismissNotice() { notice = nil }

    /// The rows and columns that fit now. Turning the phone or opening the keyboard gives many; the last one counts.
    func fit(_ size: RexSize) {
        guard size != self.size else { return }
        self.size = size
        resizing?.cancel()
        resizing = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, let source else { return }
            if source.isPlain { _ = screen.resized(size) }
            await source.resize(size)
        }
    }
}
