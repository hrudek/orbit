import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The values Orbit needs from Executor that differ per owner: found after sign-in and kept in app defaults (no
/// secrets), so a fork works without editing the source.
struct ExecutorDiscovery: Codable, Equatable, Sendable {
    var organizationSlug: String?
    var t3Accounts: [AgentAccount] = []
    var t3AccountID: String?
    var openCodeAccounts: [AgentAccount] = []
    var openCodeAccountID: String?
    /// nil while the OpenCode app lacks a session tool Orbit needs.
    var openCodeTools: OpenCodeTools?

    func accounts(_ agent: CodingAgent) -> [AgentAccount] {
        agent == .t3Code ? t3Accounts : openCodeAccounts
    }

    func accountID(_ agent: CodingAgent) -> String? {
        agent == .t3Code ? t3AccountID : openCodeAccountID
    }

    func account(_ agent: CodingAgent) -> AgentAccount? {
        accounts(agent).first { $0.id == accountID(agent) }
    }

    /// The agent can take builds: it has an account and, for OpenCode, the session tools.
    func isReady(_ agent: CodingAgent) -> Bool {
        accountID(agent) != nil && (agent == .t3Code || openCodeTools != nil)
    }

    /// Keeps the chosen account if it is still listed, else takes the first.
    mutating func setAccounts(_ accounts: [AgentAccount], for agent: CodingAgent) {
        let chosen = (accounts.first { $0.id == accountID(agent) } ?? accounts.first)?.id
        switch agent {
        case .t3Code: (t3Accounts, t3AccountID) = (accounts, chosen)
        case .openCode: (openCodeAccounts, openCodeAccountID) = (accounts, chosen)
        }
    }

    mutating func selectAccount(_ id: String, for agent: CodingAgent) {
        guard accounts(agent).contains(where: { $0.id == id }) else { return }
        switch agent {
        case .t3Code: t3AccountID = id
        case .openCode: openCodeAccountID = id
        }
    }
}

enum ExecutorDiscoveryParser {
    static func whoamiRequest(token: String) -> URLRequest {
        var request = URLRequest(url: ExecutorConfig.whoamiURL)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// `GET /mcp/whoami` answers `{"organization": {"id", "slug", "name"}, ...}`.
    static func organizationSlug(fromWhoami json: JSONValue) -> String? {
        json["organization"]?["slug"]?.string ?? json["organizationSlug"]?.string
    }

    /// T3 Code needs only its accounts; OpenCode's session tools come along, as their paths vary.
    static func searchInput(_ agent: CodingAgent) -> JSONValue {
        switch agent {
        case .t3Code: ["namespace": "t3-code", "limit": 1]
        case .openCode: ["namespace": "opencode", "query": "session", "limit": 50]
        }
    }

    /// Executor's `search` lists an app's accounts once per namespace, as `"service: acc_1 (devbox) | acc_2 (laptop)"`.
    static func accounts(fromSearch value: JSONValue, agent: CodingAgent) -> [AgentAccount] {
        let namespaces = value["namespaces"]?.array ?? []
        let app = namespaces.first { $0["path"]?.string == agent.toolsPath } ?? namespaces.first { $0["app"]?.string == agent.title }
        guard let listing = app?["accounts"]?.string else { return [] }
        return listing.matches(of: /(acc_[A-Za-z0-9_-]+)(?:\s*\(([^)]*)\))?/).map { match in
            AgentAccount(id: String(match.1), label: match.2.map(String.init) ?? String(match.1))
        }
    }
}

struct ExecutorDiscoveryStore {
    var defaults: UserDefaults = .standard
    private static let key = "ExecutorDiscovery"

    func load() -> ExecutorDiscovery {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ExecutorDiscovery.self, from: $0) } ?? ExecutorDiscovery()
    }

    func save(_ discovery: ExecutorDiscovery?) {
        if let discovery {
            defaults.set(try? JSONEncoder().encode(discovery), forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
