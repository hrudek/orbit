import Foundation

/// The one SSH connection to a machine that its shells and its Rex client share, opened again when it dropped.
actor SSHLink: RexDialer {
    private let connect: @Sendable () async throws -> SSHConnection
    private var current: Task<SSHConnection, any Error>?
    private var closed = false

    init(machine: TerminalMachine, credential: SSHCredential, hostKeys: SSHHostKeyStore,
         options: SSHConnection.Options = .init(), confirm: @escaping SSHConnection.HostKeyConfirmation) {
        connect = {
            try await SSHConnection.connect(to: machine, credential: credential, hostKeys: hostKeys, options: options,
                                            confirm: confirm)
        }
    }

    func connection() async throws -> SSHConnection {
        if let current {
            do {
                let connection = try await current.value
                if connection.isOpen { return connection }
            } catch {
                if self.current == current { self.current = nil }
                throw closed ? SSHError.closed : error
            }
            if self.current == current { self.current = nil }
            return try await connection()
        }
        guard !closed else { throw SSHError.closed }
        let attempt = Task { [connect] in try await connect() }
        current = attempt
        return try await connection()
    }

    func open(_ endpoint: RexEndpoint) async throws -> any RexSocket {
        try await connection().openRex(endpoint)
    }

    func check() async -> Bool {
        guard let connection = try? await current?.value else { return false }
        return await connection.check()
    }

    /// Also ends an attempt that still connects or waits for the answer about the host's key.
    func close() async {
        closed = true
        let attempt = current
        current = nil
        attempt?.cancel()
        await (try? attempt?.value)?.close()
    }
}
