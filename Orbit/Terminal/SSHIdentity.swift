import Crypto
import Foundation
import NIOSSH

/// The Ed25519 key this device logs in with.
struct SSHIdentity: Sendable {
    let key: Curve25519.Signing.PrivateKey

    init(key: Curve25519.Signing.PrivateKey = .init()) {
        self.key = key
    }

    /// One line for `~/.ssh/authorized_keys`.
    func authorizedKeysLine(comment: String = "orbit") -> String {
        let comment = comment.split(whereSeparator: \.isWhitespace).joined(separator: "-")
        let line = String(openSSHPublicKey: NIOSSHPrivateKey(ed25519Key: key).publicKey)
        return comment.isEmpty ? line : "\(line) \(comment)"
    }
}

extension SSHIdentity: CustomStringConvertible, CustomReflectable {
    var description: String { "SSHIdentity" }
    var customMirror: Mirror { Mirror(self, children: []) }
}

protocol TerminalSecretStore: Sendable {
    func data(account: String) throws -> Data?
    func set(_ data: Data, account: String) throws
    func delete(account: String) throws
}

#if canImport(Security)
extension Keychain: TerminalSecretStore {}
#endif

struct SSHIdentityStore: Sendable {
    private static let account = "ed25519"

    var secrets: any TerminalSecretStore

    #if canImport(Security)
    /// The Keychain of this device; its items are not synced.
    static let device = SSHIdentityStore(secrets: Keychain(service: "dev.rudek.orbit.ssh"))
    #endif

    func identity() throws -> SSHIdentity? {
        try secrets.data(account: Self.account).map { SSHIdentity(key: try .init(rawRepresentation: $0)) }
    }

    /// The stored key, or a new one on first use. An unreadable key is an error and is never replaced.
    func identityOrNew() throws -> SSHIdentity {
        if let identity = try identity() { return identity }
        let identity = SSHIdentity()
        try secrets.set(identity.key.rawRepresentation, account: Self.account)
        return identity
    }

    func delete() throws {
        try secrets.delete(account: Self.account)
    }
}

enum SSHCredential: Sendable, CustomStringConvertible, CustomReflectable {
    case key(SSHIdentity)
    /// Kept in memory only.
    case password(String)

    var description: String {
        switch self {
        case .key: "key"
        case .password: "password"
        }
    }

    var customMirror: Mirror { Mirror(self, children: []) }
}
