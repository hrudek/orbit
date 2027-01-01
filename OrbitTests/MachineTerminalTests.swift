import Foundation
import NIOConcurrencyHelpers
import Testing

private extension NIOLockedValueBox where Value: Sendable {
    var now: Value { withLockedValue { $0 } }
}

@MainActor
private final class FakeScreen: TerminalScreen {
    var text = ""
    var size: RexSize?
    var readsSnapshots = true
    var questionsDropped = 0
    func startOver() { text = "" }
    func dropQuestions() { questionsDropped += 1 }
    func expectSnapshot() { text = "" }
    func feed(_ data: Data) { text += String(decoding: data, as: UTF8.self) }
    func resized(_ size: RexSize) -> Bool {
        self.size = size
        return readsSnapshots
    }
    func apply(_ theme: RexTheme) {}
}

private final class FakeSource: TerminalSource {
    let isPlain: Bool
    let uncertainInput: AsyncStream<String>
    let uncertain: AsyncStream<String>.Continuation
    let output: AsyncStream<RexTerminal.Event>.Continuation
    let sent = NIOLockedValueBox<[String]>([])
    let size: NIOLockedValueBox<RexSize?>
    let isDetached = NIOLockedValueBox(false)
    private let events: AsyncStream<RexTerminal.Event>

    init(isPlain: Bool, size: RexSize) {
        self.isPlain = isPlain
        self.size = NIOLockedValueBox(size)
        (events, output) = AsyncStream.makeStream()
        (uncertainInput, uncertain) = AsyncStream.makeStream()
    }

    func next() async throws -> RexTerminal.Event? {
        for await event in events { return event }
        return nil
    }
    func send(_ text: String) { sent.withLockedValue { $0.append(text) } }
    func takeInputAgain() {}
    func resize(_ size: RexSize) async { self.size.withLockedValue { $0 = size } }
    func detach() async {
        isDetached.withLockedValue { $0 = true }
        // A dead connection: letting go must not hold anything up.
        try? await Task.sleep(for: .seconds(3600))
    }
}

private final class FakeHost: TerminalHost {
    struct State {
        var connectError: (any Error)?
        var plain: RexError?
        var sessions: [RexSession] = []
        var shellErrors: [any Error] = []
        var opened: [FakeSource] = []
        var closed: [String] = []
        var wakes = 0
        var left = false
        var asks = false
        /// Opening a terminal takes until this is false.
        var isSlow = false
        var lists = 0
    }

    let state: NIOLockedValueBox<State>
    let updates: AsyncStream<RexClient.Update>
    let report: AsyncStream<RexClient.Update>.Continuation
    let confirm = NIOLockedValueBox<SSHConnection.HostKeyConfirmation?>(nil)

    init(_ change: (inout State) -> Void = { _ in }) {
        var state = State()
        change(&state)
        self.state = NIOLockedValueBox(state)
        (updates, report) = AsyncStream.makeStream()
    }

    var opened: [FakeSource] { state.withLockedValue(\.opened) }

    func connect() async throws -> RexError? {
        if state.withLockedValue(\.asks), let confirm = confirm.now {
            guard await confirm(DemoTerminalHost.key(1)) else { throw SSHError.hostKeyRejected }
        }
        if let error = state.withLockedValue(\.connectError) { throw error }
        return state.withLockedValue(\.plain)
    }

    func sessions() async throws -> [RexSession] {
        state.withLockedValue { state in
            state.lists += 1
            return state.sessions
        }
    }
    func createSession() async throws -> RexBlockAddress {
        state.withLockedValue { $0.sessions.append(session("new", ["n"])) }
        return RexBlockAddress(session: "new", block: "n")
    }
    func attach(_ address: RexBlockAddress, size: RexSize) async throws -> any TerminalSource {
        await pause()
        return open(FakeSource(isPlain: false, size: size))
    }
    func closeSession(_ id: RexSession.ID) async throws {
        state.withLockedValue { state in
            state.closed.append(id)
            state.sessions.removeAll { $0.id == id }
        }
    }
    func closeBlock(_ address: RexBlockAddress) async throws { state.withLockedValue { $0.closed.append(address.block) } }
    func shell(size: RexSize) async throws -> any TerminalSource {
        let error = state.withLockedValue { $0.shellErrors.isEmpty ? nil : $0.shellErrors.removeFirst() }
        await pause()
        if let error { throw error }
        return open(FakeSource(isPlain: true, size: size))
    }
    func wake() async { state.withLockedValue { $0.wakes += 1 } }
    func leave() async {
        state.withLockedValue { $0.left = true }
        report.finish()
    }

    private func pause() async {
        while state.withLockedValue(\.isSlow) { try? await Task.sleep(for: .milliseconds(1)) }
    }

    private func open(_ source: FakeSource) -> FakeSource {
        state.withLockedValue { $0.opened.append(source) }
        return source
    }
}

private func session(_ id: String, _ blocks: [String]) -> RexSession {
    RexSession(id: id, label: id, windows: blocks.map {
        RexWindow(id: "w-\($0)", label: "", isActive: true, blocks: [
            RexBlock(id: $0, label: "", title: $0, isTerminal: true, isFocused: true, state: .available, program: nil),
        ])
    })
}

@Suite("Terminal of a machine", .timeLimit(.minutes(2)))
@MainActor
struct MachineTerminalTests {
    private let screen = FakeScreen()
    private let last = LastTerminalStore(defaults: UserDefaults(suiteName: "orbit-terminal-\(UUID().uuidString)")!)
    private let machine = TerminalMachine(address: "studio.example", user: "sam", machineID: "studio")

    private func terminal(_ host: FakeHost) -> MachineTerminal {
        MachineTerminal(machine: machine, screen: screen, last: last, retryDelay: .milliseconds(1),
                        reloadPause: .milliseconds(20)) { confirm in
            host.confirm.withLockedValue { $0 = confirm }
            return host
        }
    }

    private func eventually(_ condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func opensTheTerminalOfLastTimeAndOnlyDetachesOnLeaving() async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1", "2"])] }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        await terminal.open(RexBlockAddress(session: "a", block: "1"))
        #expect(terminal.phase == .terminal && terminal.tabs.count == 2)
        terminal.step(1)
        try await eventually { host.opened.count == 2 }
        #expect(terminal.shown?.block == "2")
        try await eventually { host.opened[0].isDetached.now }
        run.cancel()
        await run.value
        #expect(host.state.now.closed.isEmpty)

        let again = FakeHost { $0.sessions = [session("a", ["1", "2"])] }
        let next = self.terminal(again)
        let nextRun = Task { await next.run() }
        try await eventually { next.phase == .terminal && again.opened.count == 1 }
        #expect(next.shown == RexBlockAddress(session: "a", block: "2"))
        nextRun.cancel()
    }

    @Test func keepsTheScreenWhileReconnectingAndMarksInputAsWaiting() async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1"])] }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        await terminal.open(RexBlockAddress(session: "a", block: "1"))
        let source = host.opened[0]
        source.output.yield(.output(Data("hello".utf8)))
        try await eventually { screen.text == "hello" }
        host.report.yield(.state(.reconnecting(attempt: 1)))
        try await eventually { terminal.reconnecting == 1 }
        terminal.send("ls\r")
        #expect(terminal.hasWaitingInput && terminal.phase == .terminal && screen.text == "hello")
        source.uncertain.yield("rm x\r")
        host.report.yield(.state(.online))
        try await eventually { terminal.reconnecting == nil && !terminal.uncertain.isEmpty }
        #expect(!terminal.hasWaitingInput)
        terminal.send("y\r")
        #expect(source.sent.now == ["ls\r"])
        terminal.resendUncertain()
        #expect(source.sent.now == ["ls\r", "rm x\ry\r"] && terminal.uncertain.isEmpty)
        run.cancel()
    }

    @Test func uncertainInputDoesNotFollowToAnotherTerminal() async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1", "2"])] }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        await terminal.open(RexBlockAddress(session: "a", block: "1"))
        host.opened[0].uncertain.yield("rm x\r")
        try await eventually { !terminal.uncertain.isEmpty }
        await terminal.open(RexBlockAddress(session: "a", block: "2"))
        #expect(terminal.uncertain.isEmpty)
        host.opened[0].uncertain.yield("late")
        terminal.send("ls\r")
        #expect(host.opened[1].sent.now == ["ls\r"] && terminal.uncertain.isEmpty)
        try await eventually { terminal.unsent[RexBlockAddress(session: "a", block: "1")] == ["rm x\r", "late"] }
        #expect(terminal.notice != nil)
        await terminal.open(RexBlockAddress(session: "a", block: "1"))
        #expect(terminal.uncertain == ["rm x\r", "late"] && terminal.unsent.isEmpty)
        run.cancel()
    }

    @Test(arguments: [false, true]) func sizeAndTextWhileATerminalOpensArrive(isPlain: Bool) async throws {
        let host = FakeHost {
            $0.sessions = [session("a", ["1"])]
            $0.plain = isPlain ? .notInstalled : nil
            $0.isSlow = true
        }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        if !isPlain {
            try await eventually { terminal.phase == .sessions }
            Task { await terminal.open(RexBlockAddress(session: "a", block: "1")) }
            try await eventually { terminal.phase == .terminal }
            terminal.send("git ")
        } else {
            try await Task.sleep(for: .milliseconds(50))
        }
        terminal.fit(RexSize(columns: 50, rows: 20))
        try await Task.sleep(for: .milliseconds(120))
        host.state.withLockedValue { $0.isSlow = false }
        try await eventually { host.opened.first?.size.now == RexSize(columns: 50, rows: 20) }
        terminal.send("push\r")
        #expect(host.opened[0].sent.now.joined() == (isPlain ? "push\r" : "git push\r"))
        run.cancel()
    }

    @Test func aNewRunIsNotStoppedByTheOldOne() async throws {
        let old = FakeHost { $0.plain = .notInstalled }, new = FakeHost { $0.plain = .notInstalled }
        var hosts = [old, new]
        let terminal = MachineTerminal(machine: machine, screen: screen, last: last, retryDelay: .milliseconds(1)) { _ in hosts.removeFirst() }
        let first = Task { await terminal.run() }
        try await eventually { terminal.phase == .terminal }
        old.state.withLockedValue { $0.shellErrors = [SSHError.hostKeyRejected] }
        old.opened[0].output.finish()
        try await eventually { if case .problem = terminal.phase { true } else { false } }
        // As `.task(id: attempt)` does it: the new run starts while the cancelled one still cleans up.
        let second = Task { await terminal.run() }
        first.cancel()
        try await eventually { terminal.phase == .terminal }
        await first.value
        terminal.send("ls\r")
        #expect(new.opened[0].sent.now == ["ls\r"])
        second.cancel()
    }

    @Test func everyChangeReachesTheList() async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1"])] }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        host.report.yield(.sessionsChanged)
        try await eventually { host.state.now.lists == 2 }
        host.state.withLockedValue { $0.sessions = [session("a", ["1"]), session("b", ["2"])] }
        host.report.yield(.sessionsChanged)
        try await eventually { terminal.sessions?.count == 2 }
        run.cancel()
    }

    @Test func aPlainShellComesBackEmptyHandedAfterADrop() async throws {
        let host = FakeHost {
            $0.plain = .notInstalled
        }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .terminal }
        #expect(terminal.isPlain)
        host.state.withLockedValue { $0.shellErrors = [SSHError.unreachable(""), SSHError.timedOut] }
        host.opened[0].uncertain.yield("make deploy\r")
        host.opened[0].output.finish()
        try await eventually { host.opened.count == 2 && terminal.reconnecting == nil && !terminal.uncertain.isEmpty }
        #expect(terminal.notice != nil)
        terminal.send("ls\r")
        #expect(host.opened[1].sent.now.isEmpty && terminal.uncertain == ["make deploy\r", "ls\r"])
        host.opened[1].output.yield(.exited(code: 0))
        host.opened[1].output.finish()
        try await eventually { terminal.phase == .ended }
        run.cancel()
    }

    @Test func asksAboutANewKeyAndStopsWhenRefused() async throws {
        let host = FakeHost { $0.asks = true }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .trust(DemoTerminalHost.key(1)) }
        terminal.answer(false)
        await run.value
        guard case .problem(let problem) = terminal.phase else { return #expect(Bool(false)) }
        #expect(problem.step == .retry)
        try await eventually { host.state.now.left }
    }

    @Test func leavingDuringTheQuestionEndsIt() async throws {
        let host = FakeHost { $0.asks = true }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase != .connecting }
        run.cancel()
        await run.value
    }

    @Test func closesOnlyWhatItIsToldTo() async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1"]), session("b", ["2"])] }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        await terminal.closeSession("a")
        #expect(host.state.now.closed == ["a"])
        #expect(terminal.sessions?.map(\.id) == ["b"])
        await terminal.createSession()
        #expect(terminal.shown?.session == "new" && terminal.phase == .terminal)
        run.cancel()
    }

    @Test func textTypedWhileANewShellOpensArrives() async throws {
        let host = FakeHost { $0.plain = .notInstalled }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .terminal }
        host.opened[0].output.yield(.exited(code: 0))
        host.opened[0].output.finish()
        try await eventually { terminal.phase == .ended }
        #expect(!terminal.takesInput)
        terminal.send("nobody reads this")
        host.state.withLockedValue { $0.isSlow = true }
        let opening = Task { await terminal.openShell() }
        try await eventually { terminal.isBusy }
        #expect(terminal.takesInput)
        terminal.send("git ")
        host.state.withLockedValue { $0.isSlow = false }
        let dropped = screen.questionsDropped
        await opening.value
        #expect(screen.questionsDropped == dropped)
        terminal.send("push\r")
        #expect(host.opened[1].sent.now.joined() == "git push\r" && terminal.uncertain.isEmpty)
        run.cancel()
    }

    @Test(arguments: ["block", "session", "exit"]) func nothingWaitsInAClosedTerminal(_ way: String) async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1"])] }
        let terminal = terminal(host), address = RexBlockAddress(session: "a", block: "1")
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        await terminal.open(address)
        host.opened[0].uncertain.yield("rm x\r")
        try await eventually { !terminal.uncertain.isEmpty }
        switch way {
        case "block": await terminal.closeBlock(address)
        case "session": await terminal.closeSession("a")
        default: host.opened[0].output.finish()
        }
        try await eventually { terminal.phase == .sessions && !terminal.isBusy }
        host.opened[0].uncertain.yield("late")
        try await Task.sleep(for: .milliseconds(20))
        #expect(terminal.unsent.isEmpty && terminal.uncertain.isEmpty)
        #expect(terminal.notice == (way == "exit" ? "The terminal was closed, and with it the text that may not have arrived." : nil))
        run.cancel()
    }

    @Test func textWaitsInATerminalThatWasOpenedAgain() async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1"])] }
        let terminal = terminal(host), address = RexBlockAddress(session: "a", block: "1")
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        await terminal.open(address)
        // Only its stream failed.
        host.opened[0].output.finish()
        try await eventually { terminal.phase == .sessions }
        await terminal.open(address)
        host.opened[1].uncertain.yield("rm x\r")
        try await eventually { !terminal.uncertain.isEmpty }
        terminal.showSessions()
        #expect(terminal.unsent == [address: ["rm x\r"]] && terminal.notice != nil)
        run.cancel()
    }

    @Test func onlyTheLastOfManySizesIsSent() async throws {
        let host = FakeHost { $0.sessions = [session("a", ["1"])] }
        let terminal = terminal(host)
        let run = Task { await terminal.run() }
        try await eventually { terminal.phase == .sessions }
        await terminal.open(RexBlockAddress(session: "a", block: "1"))
        for rows in 10...30 { terminal.fit(RexSize(columns: 50, rows: rows)) }
        try await eventually { host.opened[0].size.now == RexSize(columns: 50, rows: 30) }
        // The picture follows when Rex says so.
        #expect(screen.size == nil)
        run.cancel()
    }

    @Test(arguments: [
        (SSHError.unreachable("no route") as any Error, TerminalProblem.Step.retry, "Tailscale"),
        (SSHError.loginRejected(allowsPassword: true), .setUp, "sam"),
        (SSHError.hostKeyChanged(known: DemoTerminalHost.key(1), offered: DemoTerminalHost.key(2)), .forgetKey, "different key"),
    ])
    func everyProblemNamesOneStep(_ error: any Error, _ step: TerminalProblem.Step, _ hint: String) {
        let problem = TerminalProblem(error, machine: machine)
        #expect(problem.step == step && problem.advice.contains(hint))
        #expect(TerminalProblem(error, machine: machine, hasNetwork: false).title.contains("offline"))
    }
}

@Suite("Installing the key")
struct KeyInstallTests {
    private func run(_ command: String, home: URL) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func mode(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }

    /// Once into nothing, once behind a line without an end.
    @Test(arguments: [nil, "ssh-ed25519 AAAAother someone"])
    func addsTheLineOnceWithTheRightPermissions(_ existing: String?) throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "orbit home \(UUID().uuidString)")
        let folder = home.appending(path: ".ssh")
        let file = folder.appending(path: "authorized_keys")
        try FileManager.default.createDirectory(at: existing == nil ? home : folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try existing.map { try Data($0.utf8).write(to: file) }
        let identity = SSHIdentity()
        #expect(try run(identity.installCommand, home: home) == 0)
        #expect(try run(identity.installCommand, home: home) == 0)
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(lines == [existing, identity.authorizedKeysLine()].compactMap(\.self))
        #expect(try mode(folder) == 0o700)
        #expect(try mode(file) == 0o600)
    }
}

@Suite("Typed text")
struct TypedTextTests {
    @Test func aCorrectionDeletesOnlyWhatChanged() {
        var text = TypedText()
        text.append("git comit")
        let change = text.replace(4..<9, with: "commit")
        #expect(change.deletions == 2 && change.insertion == "mit" && text.typed == "git commit")
        text.removeLast()
        #expect(text.typed == "git commi")
    }

    @Test func countsCharactersNotUnits() {
        var text = TypedText()
        text.append("a👩‍🔧")
        let change = text.replace(1..<text.typed.utf16.count, with: "b")
        #expect(change.deletions == 1 && change.insertion == "b")
    }
}
