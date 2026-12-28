import Foundation
import NIOConcurrencyHelpers

/// An invented machine for demo mode: no network, the same screens. What it does depends on the machine's name.
final class DemoTerminalHost: TerminalHost {
    let updates: AsyncStream<RexClient.Update>

    private struct State {
        var sessions = DemoTerminalHost.sessions
        var shell: DemoTerminalSource?
        var isDown = false
    }

    private let machine: TerminalMachine
    private let confirm: SSHConnection.HostKeyConfirmation
    private let report: AsyncStream<RexClient.Update>.Continuation
    private let state = NIOLockedValueBox(State())

    init(machine: TerminalMachine, confirm: @escaping SSHConnection.HostKeyConfirmation) {
        self.machine = machine
        self.confirm = confirm
        (updates, report) = AsyncStream.makeStream()
    }

    static func key(_ seed: UInt8) -> SSHHostKey { SSHHostKey(line: "ssh-ed25519 " + Data(repeating: seed, count: 51).base64EncodedString()) }

    func connect() async throws -> RexError? {
        try await Task.sleep(for: .milliseconds(machine.machineID == "studio-laptop" ? 1500 : 300))
        switch machine.machineID {
        case "cloud-one":
            guard await confirm(Self.key(1)) else { throw SSHError.hostKeyRejected }
        case "garden-pi": throw SSHError.unreachable("")
        case "media-box": throw SSHError.loginRejected(allowsPassword: true)
        case "router": throw SSHError.hostKeyChanged(known: Self.key(1), offered: Self.key(2))
        default: break
        }
        return machine.machineID == "archive" ? .notInstalled : nil
    }

    func sessions() async throws -> [RexSession] { state.withLockedValue(\.sessions) }

    func createSession() async throws -> RexBlockAddress {
        let id = UUID().uuidString
        let block = RexBlock(id: "\(id)-1", label: "", title: "fish", isTerminal: true, isFocused: true, state: .available, program: nil)
        state.withLockedValue {
            $0.sessions.append(RexSession(id: id, label: "Session \($0.sessions.count + 1)",
                                          windows: [RexWindow(id: "\(id)-w", label: "", isActive: true, blocks: [block])]))
        }
        return RexBlockAddress(session: id, block: block.id)
    }

    func attach(_ address: RexBlockAddress, size: RexSize) async throws -> any TerminalSource {
        try await Task.sleep(for: .milliseconds(150))
        return open(DemoTerminalSource.Program(rawValue: address.block) ?? .shell)
    }

    func shell(size: RexSize) async throws -> any TerminalSource {
        guard !state.withLockedValue(\.isDown) else { throw SSHError.unreachable("") }
        let source = open(.shell)
        state.withLockedValue { $0.shell = source }
        return source
    }

    private func open(_ program: DemoTerminalSource.Program) -> DemoTerminalSource {
        DemoTerminalSource(program, name: machine.address) { [weak self] in self?.drop() }
    }

    /// The command `drop` in the demo's shell: the connection is gone for a few seconds.
    private func drop() {
        let shell = state.withLockedValue { state in
            state.isDown = true
            return state.shell
        }
        Task { [report, state] in
            await shell?.detach()
            report.yield(.state(.reconnecting(attempt: 1)))
            try? await Task.sleep(for: .seconds(8))
            state.withLockedValue { $0.isDown = false }
            report.yield(.state(.online))
        }
    }

    func closeSession(_ id: RexSession.ID) async throws {
        state.withLockedValue { $0.sessions.removeAll { $0.id == id } }
    }

    func closeBlock(_ address: RexBlockAddress) async throws {
        state.withLockedValue { state in
            for session in state.sessions.indices {
                for window in state.sessions[session].windows.indices {
                    state.sessions[session].windows[window].blocks.removeAll { $0.id == address.block }
                }
                state.sessions[session].windows.removeAll(where: \.blocks.isEmpty)
            }
            state.sessions.removeAll(where: \.windows.isEmpty)
        }
    }

    func wake() async {}
    func leave() async { report.finish() }

    private static var sessions: [RexSession] {
        func block(_ program: DemoTerminalSource.Program, _ title: String, _ state: RexBlock.Program?) -> RexBlock {
            RexBlock(id: program.rawValue, label: "", title: title, isTerminal: true, isFocused: true, state: .available, program: state)
        }
        func window(_ id: String, _ label: String, _ blocks: RexBlock...) -> RexWindow {
            RexWindow(id: id, label: label, isActive: id == "w1", blocks: blocks)
        }
        return [
            RexSession(id: "s1", label: "lighthouse", windows: [
                window("w1", "agent", block(.agent, "Add tide tables to the forecast page", .blocked)),
                window("w2", "server", block(.build, "npm run dev", .working)),
                window("w3", "shell", block(.shell, "fish", nil)),
            ]),
            RexSession(id: "s2", label: "seed-library", windows: [
                window("w4", "agent", block(.done, "Fix the import of old catalogues", .done)),
            ]),
            RexSession(id: "s3", label: "monitor", windows: [window("w5", "monitor", block(.monitor, "monitor", nil))]),
        ]
    }
}

final class DemoTerminalSource: TerminalSource {
    enum Program: String {
        case agent, build, done, shell, monitor
    }

    let isPlain = true
    let uncertainInput = AsyncStream<String> { $0.finish() }

    private let program: Program
    private let name: String
    private let drop: @Sendable () -> Void
    private let events: AsyncStream<RexTerminal.Event>
    private let output: AsyncStream<RexTerminal.Event>.Continuation
    private let line = NIOLockedValueBox("")
    private let ticker = NIOLockedValueBox<Task<Void, Never>?>(nil)

    init(_ program: Program, name: String, drop: @escaping @Sendable () -> Void) {
        self.program = program
        self.name = name
        self.drop = drop
        (events, output) = AsyncStream.makeStream()
        output.yield(.reset)
        switch program {
        case .agent: print(Self.agent)
        case .done: print(Self.done)
        case .build: tick(every: 0.7) { count in
            count == 0 ? Self.build : "\u{1b}[90m[\(10 + count)]\u{1b}[0m \u{1b}[32mGET\u{1b}[0m /forecast/harbour-\(count % 7 + 1) \u{1b}[90m200 in \(8 + count % 5) ms\u{1b}[0m\n"
        }
        case .monitor: tick(every: 1, Self.monitor)
        case .shell: print("Welcome to \u{1b}[1m\(name)\u{1b}[0m. Try \u{1b}[36mhelp\u{1b}[0m.\n\n" + prompt)
        }
    }

    private var prompt: String { "\u{1b}[34m~/lighthouse\u{1b}[0m \u{1b}[35mmain\u{1b}[0m \u{1b}[32m❯\u{1b}[0m " }

    private func print(_ text: String) { output.yield(.output(Data(text.replacing("\n", with: "\r\n").utf8))) }

    private func tick(every seconds: Double, _ text: @escaping @Sendable (Int) -> String) {
        let task = Task { [weak self] in
            for count in 0... {
                guard let self, !Task.isCancelled else { return }
                print(text(count))
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
        ticker.withLockedValue { $0 = task }
    }

    func next() async throws -> RexTerminal.Event? {
        for await event in events { return event }
        return nil
    }

    func takeInputAgain() {}

    func send(_ text: String) {
        guard program == .shell || program == .agent else { return }
        guard text.first != "\u{1b}" else { return }
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\r":
                let command = line.withLockedValue { line in
                    defer { line = "" }
                    return line
                }
                print("\n")
                if program == .shell { run(command.trimmingCharacters(in: .whitespaces)) }
            case "\u{7f}":
                if line.withLockedValue({ $0.popLast() }) != nil { print("\u{8} \u{8}") }
            case "\u{3}":
                line.withLockedValue { $0 = "" }
                print("^C\n" + prompt)
            case _ where scalar.value >= 32:
                line.withLockedValue { $0.unicodeScalars.append(scalar) }
                print(String(Character(scalar)))
            default: break
            }
        }
    }

    private func run(_ command: String) {
        switch command {
        case "": break
        case "help": print("ls, colors, links, many, drop, exit\n")
        case "ls": print("\u{1b}[1;34mpages\u{1b}[0m  \u{1b}[1;34mtides\u{1b}[0m  README.md  package.json\n")
        case "colors":
            for row in [30, 90] {
                print((0..<8).map { "\u{1b}[\(row + $0)m███\u{1b}[0m" }.joined(separator: " ") + "\n")
            }
            print("\u{1b}[1mbold\u{1b}[0m \u{1b}[3mitalic\u{1b}[0m \u{1b}[4munder\u{1b}[0m \u{1b}[4:3mcurly\u{1b}[0m \u{1b}[9mstruck\u{1b}[0m \u{1b}[7minverse\u{1b}[0m \u{1b}[2mfaint\u{1b}[0m\n潮汐 🌊 ⚓️ 👩‍🔧 é ╭─┬─╮ ▁▂▃▄▅▆▇█\n")
        case "links": print("https://example.com/tides and \u{1b}]8;;https://example.org\u{1b}\\a named link\u{1b}]8;;\u{1b}\\\n")
        case "many": print((1...2000).map { "\u{1b}[3\($0 % 7 + 1)mline \($0)\u{1b}[0m of a long build log\n" }.joined())
        case "drop": drop()
        case "exit":
            output.yield(.exited(code: 0))
            output.finish()
            return
        default: print("\u{1b}[31mUnknown command:\u{1b}[0m \(command)\n")
        }
        print(prompt)
    }

    func resize(_ size: RexSize) async {}

    func detach() async {
        ticker.withLockedValue { $0?.cancel() }
        output.finish()
    }

    // MARK: Pictures

    private static let agent = """
    \u{1b}[90m> Add tide tables to the forecast page\u{1b}[0m

    \u{1b}[32m●\u{1b}[0m \u{1b}[1mRead\u{1b}[0m pages/forecast.tsx \u{1b}[90m(214 lines)\u{1b}[0m

    \u{1b}[32m●\u{1b}[0m \u{1b}[1mEdit\u{1b}[0m pages/forecast.tsx
      \u{1b}[90m41\u{1b}[0m   const wind = useWind(harbour)
      \u{1b}[48;2;20;56;38m\u{1b}[32m42 + const tides = useTides(harbour)\u{1b}[0m
      \u{1b}[48;2;66;28;32m\u{1b}[31m43 - return <Wind data={wind} />\u{1b}[0m
      \u{1b}[48;2;20;56;38m\u{1b}[32m43 + return <Forecast {...both} />\u{1b}[0m

    \u{1b}[32m●\u{1b}[0m The page shows high and low
      water now. I would like to run
      the tests before I go on.

    \u{1b}[33m╭──────────────────────────────╮
    │\u{1b}[0m \u{1b}[1mRun this command?\u{1b}[0m            \u{1b}[33m│
    │\u{1b}[0m   npm test -- forecast       \u{1b}[33m│
    │\u{1b}[0m \u{1b}[36m❯ 1. Yes\u{1b}[0m                     \u{1b}[33m│
    │\u{1b}[0m   2. No, and say why         \u{1b}[33m│
    ╰──────────────────────────────╯\u{1b}[0m

    """

    private static let done = """
    \u{1b}[90m> Fix the import of old catalogues\u{1b}[0m

    \u{1b}[32m●\u{1b}[0m All 1,204 seeds of the 1998
      catalogue import now. Dates
      without a year were the cause.

      \u{1b}[32m✓\u{1b}[0m 48 tests passed
      \u{1b}[32m✓\u{1b}[0m Committed as \u{1b}[33m3f9c2ab\u{1b}[0m

    \u{1b}[90m──────────────────────────────\u{1b}[0m
    ❯\u{20}
    """

    private static let build = """
    \u{1b}[1;36mlighthouse\u{1b}[0m \u{1b}[90mdev server\u{1b}[0m

      \u{1b}[32m➜\u{1b}[0m  Local:   \u{1b}[36mhttp://localhost:3000/\u{1b}[0m
      \u{1b}[32m➜\u{1b}[0m  ready in 412 ms


    """

    @Sendable private static func monitor(_ count: Int) -> String {
        func bar(_ share: Double, _ color: Int) -> String {
            let filled = Int(share * 20)
            return "[\u{1b}[\(color)m" + String(repeating: "|", count: filled) + "\u{1b}[0m" + String(repeating: " ", count: 20 - filled)
                + String(format: "%3d%%]", Int(share * 100))
        }
        let cores = (0..<4).map { core in "  \(core + 1) " + bar(0.3 + 0.25 * sin(Double(count + core * 2) / 2), 32) + "\u{1b}[K" }
        let memory = "Mem " + bar(0.61, 33)
        let tasks = [("1412", "38.2", "node server"), ("2077", "12.5", "agent"), ("981", "4.1", "fish"), ("640", "0.7", "sshd")]
            .map { "\u{1b}[36m\($0.0.padding(toLength: 6, withPad: " ", startingAt: 0))\u{1b}[0m\($0.1.padding(toLength: 6, withPad: " ", startingAt: 0))\($0.2)\u{1b}[K" }
        return (count == 0 ? "\u{1b}[?1049h\u{1b}[?25l\u{1b}[2J" : "") + "\u{1b}[H"
            + (cores + [memory, "", "\u{1b}[30;42mPID   CPU%  COMMAND         \u{1b}[0m"] + tasks).joined(separator: "\n")
    }
}
