import Foundation
import Testing

/// Against a real sshd and a real Rex server. `scripts/local-terminal.sh` starts throwaway ones and sets the variable.
private struct LocalHost: Decodable {
    static let path = ProcessInfo.processInfo.environment["ORBIT_TERMINAL_HOST"]

    var port: Int
    var user: String
    var hostFingerprint: String
    var key: Data

    static func load() throws -> LocalHost {
        try JSONDecoder().decode(LocalHost.self, from: Data(contentsOf: URL(filePath: try #require(path))))
    }

    func link(through port: Int? = nil, confirm: SSHConnection.HostKeyConfirmation? = nil) throws -> SSHLink {
        SSHLink(machine: TerminalMachine(address: "127.0.0.1", port: port ?? self.port, user: user),
                credential: .key(SSHIdentity(key: try .init(rawRepresentation: key))),
                hostKeys: SSHHostKeyStore(defaults: UserDefaults(suiteName: "orbit-host-\(UUID().uuidString)")!),
                confirm: confirm ?? { [hostFingerprint] in $0.fingerprint == hostFingerprint })
    }
}

@Suite("Real sshd and Rex", .enabled(if: LocalHost.path != nil), .serialized, .timeLimit(.minutes(1)))
struct TerminalHostTests {
    private let size = RexSize(columns: 90, rows: 30)

    private func say(_ text: String) { print("demo: \(text)") }

    /// Reads until the output holds `text`; returns everything read, or nil when it does not come within 15 seconds.
    private func read(_ terminal: RexTerminal, until text: String) async throws -> String? {
        let limit = Task {
            try await Task.sleep(for: .seconds(15))
            await terminal.detach()
        }
        defer { limit.cancel() }
        var seen = Data()
        while let event = try await terminal.next() {
            guard case .output(let data) = event else { continue }
            seen += data
            if seen.range(of: Data(text.utf8)) != nil { return String(decoding: seen, as: UTF8.self) }
        }
        return nil
    }

    @Test func sshShellCommandAndKeepAlive() async throws {
        let link = try LocalHost.load().link()
        let connection = try await link.connection()
        let result = try await connection.run("sh -c 'echo out; echo err >&2; exit 4'")
        #expect(result == .init(exitStatus: 4, output: Data("out\n".utf8), errors: "err\n"))
        #expect(await connection.check())
        let shell = try await connection.shell(columns: 91, rows: 31)
        shell.resize(columns: 92, rows: 32)
        try await shell.write(Data("exec sh -c 'stty size; exit 5'\n".utf8))
        var seen = Data()
        while let data = try await shell.read() { seen += data }
        #expect(String(decoding: seen, as: UTF8.self).contains("32 92"))
        #expect(await shell.exitStatus == 5)
        await link.close()
    }

    @Test func aWrongFingerprintDoesNotConnect() async throws {
        let link = try LocalHost.load().link { _ in false }
        await #expect(throws: SSHError.hostKeyRejected) { try await link.connection() }
    }

    @Test(arguments: [RexBridge.Tool.rex, .nc, .python])
    func everyBridgeReachesTheServer(tool: RexBridge.Tool) async throws {
        let link = try LocalHost.load().link()
        let socket = try await link.connection().openRex(.control, tools: [tool])
        socket.send(.text(#"{"type":"hello","api_revision":69}"#))
        guard case .text(let welcome)? = try await socket.receive() else {
            Issue.record("no welcome")
            return
        }
        #expect(welcome.contains("rex.control.v1"))
        await link.close()
    }

    /// The round trip of the README: create, type, read, drop, reconnect, same session.
    @Test(arguments: [RexClient.revision, 37])
    func aSessionSurvivesADroppedConnection(revision: Int) async throws {
        let host = try LocalHost.load()
        let proxy = try await CutProxy(to: host.port)
        let link = try host.link(through: proxy.port)
        let client = RexClient(dialer: link, newestRevision: revision)
        try await client.connect()
        let server = try #require(await client.server)
        // An older server answers with its own, lower revision.
        #expect(server.revision > 0 && server.revision <= revision)
        say("connected to Rex \(server.version ?? "?") at API revision \(server.revision)")

        let address = try await client.createSession(label: "demo-\(revision)")
        let terminal = try await client.attach(address, size: size)
        #expect(try await terminal.next() == .reset)
        let snapshot = try await terminal.next()
        guard case .output(let bytes)? = snapshot else {
            Issue.record("no snapshot")
            return
        }
        #expect(bytes.starts(with: Data("GHOSTSNP".utf8)))
        // Rex starts the account's login shell, which can be any.
        terminal.send("exec sh -c 'echo ready-$((1 + 1)); exec sh'\n")
        _ = try #require(try await read(terminal, until: "ready-2"))
        terminal.send("stty size; echo first-$((40 + 2)); x=kept\n")
        let first = try #require(try await read(terminal, until: "first-42"))
        #expect(first.contains("30 90"))
        say("session \(address.session): typed a command, read first-42 at 90x30")

        // The program goes on while the phone is away, and text typed meanwhile waits.
        terminal.send("sleep 1; echo while-$((1 + 1))-away\n")
        try await Task.sleep(for: .milliseconds(300))
        proxy.cut()
        while await client.state == .online { try await Task.sleep(for: .milliseconds(2)) }
        say("connection cut")
        terminal.send("echo second-$x-$((50 + 5))\n")
        let second = try #require(try await read(terminal, until: "second-kept-55"))
        #expect(second.contains("while-2-away"))
        #expect(!second.contains("GHOSTSNP"))
        #expect(second.components(separatedBy: "second-kept-55").count == 2)
        say("reconnected: same session, the output continued (while-2-away), the waiting text arrived once (second-kept-55)")

        let listed = try #require(try await client.sessions().first { $0.id == address.session })
        #expect(listed.label == "demo-\(revision)")
        #expect(listed.windows.first?.blocks.first?.id == address.block)
        await terminal.detach()
        #expect(try await client.sessions().contains { $0.id == address.session })
        say("detached: the session still runs")
        await client.close()
        await link.close()
        await proxy.stop()
    }

    @Test func aHostWithoutAServerSaysSo() async throws {
        let link = try LocalHost.load().link()
        let connection = try await link.connection()
        // The same script with a runtime folder that has no socket.
        let command = "env XDG_RUNTIME_DIR=/nonexistent " + RexBridge.command(tools: [.nc]).dropFirst("exec ".count)
        #expect(try await connection.run(command).exitStatus == RexBridge.notRunning)
        await link.close()
    }
}
