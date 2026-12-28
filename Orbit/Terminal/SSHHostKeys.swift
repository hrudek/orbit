import Crypto
import Foundation
import NIOSSH

struct SSHHostKey: Codable, Hashable, Sendable {
    /// `algorithm base64`, as in `known_hosts`.
    let line: String

    init(line: String) {
        self.line = line
    }

    init(_ key: NIOSSHPublicKey) {
        line = String(openSSHPublicKey: key)
    }

    var algorithm: String { String(line.prefix { $0 != " " }) }

    /// As `ssh` and `ssh-keygen -l` print it.
    var fingerprint: String {
        let blob = Data(base64Encoded: String(line.drop { $0 != " " }.dropFirst())) ?? Data()
        let digest = Data(SHA256.hash(data: blob)).base64EncodedString()
        return "SHA256:" + digest.prefix { $0 != "=" }
    }
}

/// The host keys the user accepted, one per address and port.
final class SSHHostKeyStore: @unchecked Sendable {
    enum Verdict: Equatable, Sendable {
        case trusted
        case unknown
        case changed(known: SSHHostKey)
    }

    private let defaults: UserDefaults
    private let lock = NSLock()
    private let key = "TerminalHostKeys"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func check(_ offered: SSHHostKey, address: String, port: Int) -> Verdict {
        guard let known = lock.withLock({ read()[name(address, port)] }) else { return .unknown }
        return known == offered.line ? .trusted : .changed(known: SSHHostKey(line: known))
    }

    /// Stores the key of an unknown host. Never replaces another key: that one stays and the answer is `changed`.
    @discardableResult
    func trust(_ hostKey: SSHHostKey, address: String, port: Int) -> Verdict {
        update { keys in
            let known = keys[name(address, port), default: hostKey.line]
            keys[name(address, port)] = known
            return known == hostKey.line ? .trusted : .changed(known: SSHHostKey(line: known))
        }
    }

    /// Call only when the user says the host's key was replaced on purpose; the next connection asks again.
    func forget(address: String, port: Int) {
        update { $0[name(address, port)] = nil }
    }

    private func name(_ address: String, _ port: Int) -> String { "[\(address.lowercased())]:\(port)" }

    private func read() -> [String: String] {
        defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    private func update<Result>(_ change: (inout [String: String]) -> Result) -> Result {
        lock.withLock {
            var keys = read()
            defer { defaults.set(keys, forKey: key) }
            return change(&keys)
        }
    }
}
