import Foundation
import NIOConcurrencyHelpers

/// One program's output and input: a terminal of a Rex session, a plain shell or the demo.
protocol TerminalSource: AnyObject, Sendable {
    /// Rex sends a snapshot first, answers the program's queries itself and says when a new size counts. A plain
    /// source does none of that.
    var isPlain: Bool { get }
    var uncertainInput: AsyncStream<String> { get }
    /// After text came out of `uncertainInput`, all that is typed does, until the user has decided about it.
    func takeInputAgain()
    func next() async throws -> RexTerminal.Event?
    func send(_ text: String)
    func resize(_ size: RexSize) async
    /// Lets go of it. A program in a Rex session keeps running.
    func detach() async
}

extension RexTerminal: TerminalSource {
    var isPlain: Bool { false }
}

/// A connection to one machine, for one `MachineTerminal`.
protocol TerminalHost: Sendable {
    var updates: AsyncStream<RexClient.Update> { get }
    /// Nil with Rex, else why there is only a plain shell.
    func connect() async throws -> RexError?
    func sessions() async throws -> [RexSession]
    func createSession() async throws -> RexBlockAddress
    func attach(_ address: RexBlockAddress, size: RexSize) async throws -> any TerminalSource
    func closeSession(_ id: RexSession.ID) async throws
    func closeBlock(_ address: RexBlockAddress) async throws
    func shell(size: RexSize) async throws -> any TerminalSource
    /// Finds out at once whether the connection still works, and tries again when it dropped.
    func wake() async
    func leave() async
}

struct SSHTerminalHost: TerminalHost {
    private let link: SSHLink
    private let client: RexClient

    init(link: SSHLink) {
        self.link = link
        client = RexClient(dialer: link)
    }

    var updates: AsyncStream<RexClient.Update> { client.updates }

    func connect() async throws -> RexError? {
        do {
            try await client.connect()
            return nil
        } catch let error as RexError {
            switch error {
            case .notInstalled, .notRunning, .refused, .incompatible: return error
            default: throw error
            }
        }
    }

    func sessions() async throws -> [RexSession] { try await client.sessions() }
    func createSession() async throws -> RexBlockAddress { try await client.createSession() }

    func attach(_ address: RexBlockAddress, size: RexSize) async throws -> any TerminalSource {
        for _ in 0..<20 {
            do {
                return try await client.attach(address, size: size)
            } catch RexError.alreadyAttached {
                // The same terminal was closed here a moment ago and is still being let go.
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        throw RexError.alreadyAttached
    }

    func closeSession(_ id: RexSession.ID) async throws {
        // The server only lets a client that joined a session end it.
        _ = try await client.call("session.attach", ["session_id": .string(id)])
        _ = try await client.call("session.destroy", ["session_id": .string(id)])
    }

    func closeBlock(_ address: RexBlockAddress) async throws {
        _ = try await client.call("block.close", ["session_id": .string(address.session), "block_id": .string(address.block)])
    }

    func shell(size: RexSize) async throws -> any TerminalSource {
        ShellTerminal(try await link.connection().shell(columns: size.columns, rows: size.rows))
    }

    func wake() async {
        await client.wake()
        _ = await link.check()
    }

    func leave() async {
        await client.close()
        await link.close()
    }
}

/// A login shell of its own on the SSH connection. It ends with the connection.
final class ShellTerminal: TerminalSource {
    let isPlain = true
    let uncertainInput: AsyncStream<String>

    private let shell: SSHShell
    private let input: AsyncStream<String>.Continuation
    private let ended = NIOLockedValueBox(false)

    init(_ shell: SSHShell) {
        self.shell = shell
        let uncertain: AsyncStream<String>.Continuation
        (uncertainInput, uncertain) = AsyncStream.makeStream()
        let texts: AsyncStream<String>
        (texts, input) = AsyncStream.makeStream()
        Task {
            var works = true
            for await text in texts {
                do {
                    guard works else { throw SSHError.closed }
                    try await shell.write(Data(text.utf8))
                } catch {
                    works = false
                    uncertain.yield(text)
                }
            }
            uncertain.finish()
        }
    }

    /// Nil when the connection dropped; a shell that ended by itself reports `exited` first.
    func next() async throws -> RexTerminal.Event? {
        guard !ended.withLockedValue(\.self) else { return nil }
        if let data = try? await shell.read() { return .output(data) }
        try Task.checkCancellation()
        ended.withLockedValue { $0 = true }
        return await shell.exitStatus.map { .exited(code: $0) }
    }

    func send(_ text: String) { input.yield(text) }
    /// Its shell is gone then, and a new one gets a terminal of its own.
    func takeInputAgain() {}
    func resize(_ size: RexSize) async { shell.resize(columns: size.columns, rows: size.rows) }

    func detach() async {
        input.finish()
        await shell.close()
    }
}

extension SSHIdentity {
    /// The command that lets this key log in: adds its line to `authorized_keys` once and sets the permissions sshd wants.
    var installCommand: String {
        let line = authorizedKeysLine()
        let blob = line.split(separator: " ")[1]
        return """
        exec sh -c 'umask 077; d="$HOME/.ssh"; f="$d/authorized_keys"; \
        mkdir -p "$d" && chmod 700 "$d" && touch "$f" && chmod 600 "$f" || exit 1; \
        grep -qF "\(blob)" "$f" && exit 0; \
        if [ -s "$f" ] && [ -n "$(tail -c 1 "$f")" ]; then echo >> "$f" || exit 1; fi; \
        echo "\(line)" >> "$f"'
        """
    }

    enum InstallError: Error, Equatable {
        case failed(String)
    }

    /// Logs in with the password, which is used for this and not kept, and installs the key.
    func install(on machine: TerminalMachine, password: String, hostKeys: SSHHostKeyStore,
                 confirm: @escaping SSHConnection.HostKeyConfirmation) async throws {
        let link = SSHLink(machine: machine, credential: .password(password), hostKeys: hostKeys, confirm: confirm)
        let result: SSHConnection.CommandResult
        do {
            result = try await withTaskCancellationHandler {
                try await link.connection().run(installCommand)
            } onCancel: {
                Task { await link.close() }
            }
        } catch {
            await link.close()
            throw error
        }
        await link.close()
        guard result.exitStatus == 0 else { throw InstallError.failed(result.errors.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}
