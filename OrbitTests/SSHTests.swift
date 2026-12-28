import Crypto
import Foundation
import NIOSSH
import Testing

private func freshDefaults() -> UserDefaults {
    UserDefaults(suiteName: "orbit-ssh-\(UUID().uuidString)")!
}

private final class MemorySecrets: TerminalSecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    func data(account: String) throws -> Data? { lock.withLock { items[account] } }
    func set(_ data: Data, account: String) throws { lock.withLock { items[account] = data } }
    func delete(account: String) throws { lock.withLock { items[account] = nil } }
}

private func hostKey() -> NIOSSHPrivateKey { NIOSSHPrivateKey(ed25519Key: .init()) }

private func machine(_ port: Int, user: String = "tester") -> TerminalMachine {
    TerminalMachine(address: "127.0.0.1", port: port, user: user)
}

private func failure(_ body: () async throws -> Void) async -> SSHError? {
    do {
        try await body()
        return nil
    } catch {
        return error as? SSHError
    }
}

@Suite("SSH keys and saved connections")
struct SSHStoreTests {
    /// The key and fingerprint come from `ssh-keygen`.
    @Test func matchesOpenSSH() throws {
        let line = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4f"
        #expect(SSHHostKey(line: line).algorithm == "ssh-ed25519")
        #expect(SSHHostKey(line: line).fingerprint == "SHA256:ZkAslGjFiUHdGf/WUL8rQvkib4PTvQatUV0OUQSncCA")
    }

    @Test func keepsOneKeyAndExportsOneLine() throws {
        let store = SSHIdentityStore(secrets: MemorySecrets())
        #expect(try store.identity() == nil)
        let line = try store.identityOrNew().authorizedKeysLine(comment: "my\nphone")
        #expect(line.hasPrefix("ssh-ed25519 AAAA") && line.hasSuffix(" my-phone"))
        #expect(!line.contains("\n"))
        #expect(try store.identityOrNew().authorizedKeysLine(comment: "my phone") == line)
        try store.delete()
        #expect(try store.identity() == nil)
    }

    @Test func anUnreadableKeyIsNotReplaced() throws {
        let secrets = MemorySecrets()
        try secrets.set(Data([1, 2]), account: "ed25519")
        #expect(throws: (any Error).self) { try SSHIdentityStore(secrets: secrets).identityOrNew() }
        #expect(try secrets.data(account: "ed25519") == Data([1, 2]))
    }

    @Test func secretsDoNotPrint() {
        let identity = SSHIdentity()
        for value: Any in [SSHCredential.password("hunter2"), SSHCredential.key(identity), identity] {
            var dumped = ""
            dump(value, to: &dumped)
            let text = "\(value) \(String(reflecting: value)) \(dumped)"
            #expect(!text.contains("hunter2") && !text.contains("Curve25519"))
        }
    }

    @Test func savesOneConnectionPerMachine() throws {
        let defaults = freshDefaults()
        let store = TerminalMachineStore(defaults: defaults)
        var first = TerminalMachine(address: "studio.example", user: "me", machineID: "studio")
        try store.save(first)
        try store.save(TerminalMachine(address: "other.example", user: "me"))
        first.port = 2222
        try store.save(first)
        #expect(store.machines().map(\.port) == [2222, 22])
        let replacement = TerminalMachine(address: "new.example", user: "me", machineID: "studio")
        try store.save(replacement)
        #expect(store.machine(for: "studio") == replacement)
        #expect(store.machines().count == 2)
        try store.remove(replacement.id)
        #expect(store.machine(for: "studio") == nil)
    }

    @Test func hostKeysAreKeptPerPortAndNeverReplacedSilently() {
        let store = SSHHostKeyStore(defaults: freshDefaults())
        let known = SSHHostKey(hostKey().publicKey), other = SSHHostKey(hostKey().publicKey)
        #expect(store.check(known, address: "Host", port: 22) == .unknown)
        store.trust(known, address: "Host", port: 22)
        #expect(store.check(known, address: "host", port: 22) == .trusted)
        #expect(store.check(other, address: "host", port: 22) == .changed(known: known))
        #expect(store.check(known, address: "host", port: 23) == .unknown)
        #expect(store.trust(other, address: "host", port: 22) == .changed(known: known))
        #expect(store.check(known, address: "host", port: 22) == .trusted)
        store.forget(address: "host", port: 22)
        #expect(store.check(other, address: "host", port: 22) == .unknown)
    }
}

// The whole test run keeps every core busy, so the limits are far above what a test needs.
@Suite("SSH connection", .timeLimit(.minutes(3)))
struct SSHConnectionTests {
    private let hostKeys = SSHHostKeyStore(defaults: freshDefaults())

    private func connect(_ server: SSHTestServer, _ credential: SSHCredential = .password(SSHTestServer.password),
                         user: String = "tester", options: SSHConnection.Options = .init()) async throws -> SSHConnection {
        try await SSHConnection.connect(to: machine(server.port, user: user), credential: credential, hostKeys: hostKeys,
                                        options: options) { _ in true }
    }

    @Test func logsInWithTheDeviceKeyAndRunsACommand() async throws {
        let identity = SSHIdentity()
        let server = try await SSHTestServer(hostKey: hostKey(), authorizedKey: identity.authorizedKeysLine())
        let connection = try await connect(server, .key(identity))
        let result = try await connection.run("uptime")
        #expect(result == .init(exitStatus: 3, output: Data("ran uptime".utf8), errors: "warning"))
        #expect(await connection.check())
        await connection.close()
        #expect(!connection.isOpen)
        await #expect(throws: SSHError.closed) { try await connection.run("uptime") }
        await server.stop()
    }

    @Test func shellEchoesAndResizes() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        let connection = try await connect(server)
        let shell = try await connection.shell(columns: 80, rows: 24)
        #expect(try await shell.read() == Data("size 80x24\n".utf8))
        try await shell.write(Data("hi".utf8))
        #expect(try await shell.read() == Data("hi".utf8))
        shell.resize(columns: 100, rows: 30)
        #expect(try await shell.read() == Data("size 100x30\n".utf8))
        await shell.close()
        #expect(try await shell.read() == nil)
        #expect(connection.isOpen)
        await server.stop()
    }

    @Test func aDroppedConnectionEndsTheShell() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        let shell = try await connect(server).shell(columns: 80, rows: 24)
        _ = try await shell.read()
        server.dropClients()
        #expect(try await shell.read() == nil)
        #expect(await shell.exitStatus == nil)
        await server.stop()
    }

    @Test func aCancelledReadLosesNothing() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        let shell = try await connect(server).shell(columns: 80, rows: 24)
        _ = try await shell.read()
        let read = Task { try await shell.read() }
        read.cancel()
        await #expect(throws: CancellationError.self) { try await read.value }
        try await shell.write(Data("kept".utf8))
        #expect(try await shell.read() == Data("kept".utf8))
        await server.stop()
    }

    @Test func aCancelledReaderThatReadsOnceMoreDisturbsNobody() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        let shell = try await connect(server).shell(columns: 80, rows: 24)
        _ = try await shell.read()
        let new = Task { try await shell.read() }
        try await Task.sleep(for: .milliseconds(100))
        let old = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await shell.read()
        }
        old.cancel()
        await #expect(throws: CancellationError.self) { try await old.value }
        try await shell.write(Data("kept".utf8))
        #expect(try await new.value == Data("kept".utf8))
        await server.stop()
    }

    @Test func rejectedLogins() async throws {
        let server = try await SSHTestServer(hostKey: hostKey(), authorizedKey: SSHIdentity().authorizedKeysLine())
        let rejected = SSHError.loginRejected(allowsPassword: true)
        #expect(await failure { _ = try await connect(server, .password("wrong")) } == rejected)
        #expect(await failure { _ = try await connect(server, .key(SSHIdentity())) } == rejected)
        #expect(await failure { _ = try await connect(server, user: "nobody") } == rejected)
        await server.stop()
    }

    @Test func asksOnceForANewHostAndBlocksAChangedKey() async throws {
        let first = hostKey(), second = hostKey()
        let server = try await SSHTestServer(hostKey: first)
        let target = machine(server.port)
        let password = SSHCredential.password(SSHTestServer.password)
        #expect(await failure {
            _ = try await SSHConnection.connect(to: target, credential: password, hostKeys: hostKeys) { _ in false }
        } == .hostKeyRejected)
        // A no is not stored, and the question shows the key of this host.
        let connection = try await SSHConnection.connect(to: target, credential: password, hostKeys: hostKeys) {
            $0 == SSHHostKey(first.publicKey)
        }
        await connection.close()
        _ = try await SSHConnection.connect(to: target, credential: password, hostKeys: hostKeys) { _ in
            Issue.record("asked for a known host")
            return false
        }
        await server.stop()

        let impostor = try await SSHTestServer(hostKey: second)
        hostKeys.trust(SSHHostKey(first.publicKey), address: "127.0.0.1", port: impostor.port)
        #expect(await failure {
            _ = try await SSHConnection.connect(to: machine(impostor.port), credential: password, hostKeys: hostKeys) { _ in
                Issue.record("asked for a changed key")
                return true
            }
        } == .hostKeyChanged(known: SSHHostKey(first.publicKey), offered: SSHHostKey(second.publicKey)))
        #expect(hostKeys.check(SSHHostKey(first.publicKey), address: "127.0.0.1", port: impostor.port) == .trusted)
        await impostor.stop()
    }

    @Test func aKeyStoredDuringTheQuestionIsNotReplaced() async throws {
        let offered = hostKey(), stored = SSHHostKey(hostKey().publicKey)
        let server = try await SSHTestServer(hostKey: offered)
        #expect(await failure {
            _ = try await SSHConnection.connect(to: machine(server.port), credential: .password(SSHTestServer.password),
                                                hostKeys: hostKeys) { _ in
                hostKeys.trust(stored, address: "127.0.0.1", port: server.port)
                return true
            }
        } == .hostKeyChanged(known: stored, offered: SSHHostKey(offered.publicKey)))
        #expect(hostKeys.check(stored, address: "127.0.0.1", port: server.port) == .trusted)
        await server.stop()
    }

    @Test func unreachableAndSilentHosts() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        await server.stop()
        guard case .unreachable = await failure({ _ = try await connect(server) }) else {
            Issue.record("a closed port must be unreachable")
            return
        }
        // Accepts the connection and says nothing.
        let silent = try await CutProxy(to: server.port)
        let quick = SSHConnection.Options(loginTimeout: .milliseconds(300))
        let error = await failure {
            _ = try await SSHConnection.connect(to: machine(silent.port), credential: .password(""), hostKeys: hostKeys,
                                                options: quick) { _ in true }
        }
        #expect(error == .timedOut || error == .closed)
        await silent.stop()
    }

    @Test func theFingerprintQuestionStopsTheClock() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        let connection = try await SSHConnection.connect(
            to: machine(server.port), credential: .password(SSHTestServer.password), hostKeys: hostKeys,
            options: .init(loginTimeout: .seconds(1))
        ) { _ in
            try? await Task.sleep(for: .milliseconds(1500))
            return true
        }
        #expect(connection.isOpen)
        await server.stop()
    }

    @Test func aSilentConnectionIsClosed() async throws {
        let server = try await SSHTestServer(hostKey: hostKey(), answersKeepAlive: false)
        let connection = try await connect(server, options: .init(keepAlive: .milliseconds(100)))
        while connection.isOpen { try await Task.sleep(for: .milliseconds(10)) }
        await server.stop()
    }

    @Test(arguments: [(RexBridge.notInstalled, RexError.notInstalled), (RexBridge.notRunning, .notRunning)])
    func aHostWithoutRexSaysWhy(exitStatus: Int, expected: RexError) async throws {
        let server = try await SSHTestServer(hostKey: hostKey(), exitStatus: exitStatus)
        let connection = try await connect(server)
        await #expect(throws: expected) { _ = try await connection.openRex(.control, timeout: .seconds(120)) }
        #expect(connection.isOpen)
        await server.stop()
    }

    @Test func aCancelledConnectionAttemptEnds() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        let (asked, ask) = AsyncStream<Void>.makeStream()
        let attempt = Task {
            try await SSHConnection.connect(to: machine(server.port), credential: .password(SSHTestServer.password),
                                            hostKeys: hostKeys) { _ in
                ask.yield()
                try? await Task.sleep(for: .milliseconds(200))
                return true
            }
        }
        for await _ in asked { break }
        attempt.cancel()
        await #expect(throws: CancellationError.self) { _ = try await attempt.value }
        await server.stop()
    }

    @Test func closingTheLinkEndsAnOpenQuestion() async throws {
        let key = hostKey()
        let server = try await SSHTestServer(hostKey: key)
        let (asked, ask) = AsyncStream<Void>.makeStream()
        let link = SSHLink(machine: machine(server.port), credential: .password(SSHTestServer.password), hostKeys: hostKeys) { _ in
            ask.yield()
            // Ends only when it is cancelled; its late yes must not count.
            try? await Task.sleep(for: .seconds(3600))
            return true
        }
        let attempt = Task { try await link.connection() }
        for await _ in asked { break }
        await link.close()
        await #expect(throws: SSHError.closed) { try await attempt.value }
        #expect(hostKeys.check(SSHHostKey(key.publicKey), address: "127.0.0.1", port: server.port) == .unknown)
        await server.stop()
    }

    @Test func theLinkOpensOneConnectionAndReplacesADroppedOne() async throws {
        let server = try await SSHTestServer(hostKey: hostKey())
        let link = SSHLink(machine: machine(server.port), credential: .password(SSHTestServer.password), hostKeys: hostKeys) { _ in true }
        async let one = link.connection()
        async let two = link.connection()
        let first = try await one
        #expect(try await two === first)
        server.dropClients()
        while first.isOpen { try await Task.sleep(for: .milliseconds(5)) }
        let second = try await link.connection()
        #expect(second !== first && second.isOpen)
        await link.close()
        #expect(!second.isOpen)
        await #expect(throws: SSHError.closed) { try await link.connection() }
        await server.stop()
    }
}
