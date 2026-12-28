import Foundation

/// Where the terminal gets its connections and keys from: the real ones, or invented ones in demo mode.
@MainActor
struct TerminalAccess {
    var machines: TerminalMachineStore
    var last: LastTerminalStore
    var hostKeys: SSHHostKeyStore
    var identity: () throws -> SSHIdentity
    var makeHost: (TerminalMachine, @escaping SSHConnection.HostKeyConfirmation) throws -> any TerminalHost
    var install: (TerminalMachine, String, @escaping SSHConnection.HostKeyConfirmation) async throws -> Void

    static let device = connecting(with: .device, defaults: .standard)

    private static func connecting(with identities: SSHIdentityStore, defaults: UserDefaults) -> TerminalAccess {
        let hostKeys = SSHHostKeyStore(defaults: defaults)
        return TerminalAccess(
            machines: TerminalMachineStore(defaults: defaults), last: LastTerminalStore(defaults: defaults), hostKeys: hostKeys,
            identity: { try identities.identityOrNew() },
            makeHost: { machine, confirm in
                SSHTerminalHost(link: SSHLink(machine: machine, credential: .key(try identities.identityOrNew()), hostKeys: hostKeys,
                                              confirm: confirm))
            },
            install: { machine, password, confirm in
                try await identities.identityOrNew()
                    .install(on: machine, password: password, hostKeys: hostKeys, confirm: confirm)
            })
    }

    /// Every machine of the demo is set up but `cloud-one`.
    static let demo: TerminalAccess = {
        let name = "OrbitTerminalDemo"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let machines = TerminalMachineStore(defaults: defaults)
        for id in ["studio-laptop", "workbench", "media-box", "garden-pi", "router", "archive"] {
            try? machines.save(TerminalMachine(address: id, user: "sam", machineID: id))
        }
        let identity = SSHIdentity()
        return TerminalAccess(
            machines: machines, last: LastTerminalStore(defaults: defaults), hostKeys: SSHHostKeyStore(defaults: defaults),
            identity: { identity },
            makeHost: { DemoTerminalHost(machine: $0, confirm: $1) },
            install: { _, _, confirm in
                try await Task.sleep(for: .seconds(1))
                guard await confirm(DemoTerminalHost.key(1)) else { throw SSHError.hostKeyRejected }
            })
    }()

    /// Real connections in demo mode, to try them against a local sshd. The Keychain needs a signed app, which a local
    /// simulator build is not, so this has a key of its own.
    private static let local: TerminalAccess = {
        struct Secrets: TerminalSecretStore {
            func data(account: String) -> Data? { UserDefaults(suiteName: "OrbitTerminalLocal")?.data(forKey: account) }
            func set(_ data: Data, account: String) { UserDefaults(suiteName: "OrbitTerminalLocal")?.set(data, forKey: account) }
            func delete(account: String) { UserDefaults(suiteName: "OrbitTerminalLocal")?.removeObject(forKey: account) }
        }
        return connecting(with: SSHIdentityStore(secrets: Secrets()), defaults: UserDefaults(suiteName: "OrbitTerminalLocal")!)
    }()

    static var current: TerminalAccess {
        guard OrbitModel.shared.demoMode else { return device }
        return UserDefaults.standard.string(forKey: "OrbitDemoTerminal") == "local" ? local : demo
    }
}
