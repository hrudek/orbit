import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A T3 Code account linked in Executor, as `search` lists it for the `t3-code` app.
struct T3Account: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var label: String
}

/// The values Orbit needs from Executor and T3 Code that differ per owner: found after sign-in and kept in app
/// defaults (no secrets), so a fork works without editing the source.
struct ExecutorDiscovery: Codable, Equatable, Sendable {
    var organizationSlug: String?
    var t3Accounts: [T3Account] = []
    var t3AccountID: String?
    /// The T3 Code project for changes to Orbit itself; nil means "No project".
    var orbitProjectID: String?
    var orbitProjectTitle: String?
    /// Set once projects were looked up with the current account.
    var projectsChecked = false

    var t3Account: T3Account? { t3Accounts.first { $0.id == t3AccountID } }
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

    static let searchInput: JSONValue = ["namespace": "t3-code", "limit": 1]

    /// Executor's `search` lists an app's accounts once per namespace, as `"service: acc_1 (devbox) | acc_2 (laptop)"`.
    static func t3Accounts(fromSearch value: JSONValue) -> [T3Account] {
        let namespaces = value["namespaces"]?.array ?? []
        let t3 = namespaces.first { $0["path"]?.string == #"tools["t3-code"]"# } ?? namespaces.first { $0["app"]?.string == "T3 Code" }
        guard let listing = t3?["accounts"]?.string else { return [] }
        return listing.matches(of: /(acc_[A-Za-z0-9_-]+)(?:\s*\(([^)]*)\))?/).map { match in
            T3Account(id: String(match.1), label: match.2.map(String.init) ?? String(match.1))
        }
    }

    /// The fork's own repository, from the `OrbitRepository` Info.plist key ("owner/repo").
    static func repositoryKey(_ repository: String?) -> String? {
        guard let repository = repository?.trimmingCharacters(in: .whitespaces), repository.contains("/") else { return nil }
        return "github.com/" + repository.lowercased()
    }

    /// From `t3_project_list`: the live project whose repository (or its origin) is `repository`, else one titled
    /// "Orbit". nil: use "No project".
    static func orbitProject(fromList value: JSONValue, repository: String?) throws -> (id: String, title: String)? {
        guard let projects = try ExecutorClient.mcpToolValue(value)["projects"]?.array else {
            throw ExecutorError.unreadableResponse("t3_project_list")
        }
        let live = projects.filter { ($0["deletedAt"] ?? .null) == .null && ($0["archivedAt"] ?? .null) == .null }
        let key = repositoryKey(repository)
        let byRepository = key.flatMap { key in
            live.first { project in
                let identity = project["repositoryIdentity"]
                return [identity?["canonicalKey"]?.string, identity?["origin"]?["canonicalKey"]?.string]
                    .contains { $0?.lowercased() == key }
            }
        }
        guard let project = byRepository ?? live.first(where: { $0["title"]?.string == "Orbit" }),
              let id = project["id"]?.string else { return nil }
        return (id, project["title"]?.string ?? "Orbit")
    }

    /// Shown once when core changes go to "No project".
    static let scratchNotice = """
    T3 Code works in "No project" because no T3 Code project for this repository or named "Orbit" exists. Add \
    your Orbit checkout as a project in T3 Code, then tap Re-detect in Settings › Executor.
    """
}

struct ExecutorDiscoveryStore {
    var defaults: UserDefaults = .standard
    private static let key = "ExecutorDiscovery"
    private static let noticeKey = "ExecutorDiscoveryScratchNoticeShown"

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

    /// True the first time only.
    func takeScratchNotice() -> Bool {
        guard !defaults.bool(forKey: Self.noticeKey) else { return false }
        defaults.set(true, forKey: Self.noticeKey)
        return true
    }
}
