import Foundation

/// A coding agent on the owner's server that builds complex apps, reached through its Executor app.
enum CodingAgent: String, Codable, CaseIterable, Identifiable, Sendable {
    case t3Code = "t3-code"
    case openCode = "opencode"

    var id: Self { self }

    var title: String {
        switch self {
        case .t3Code: "T3 Code"
        case .openCode: "OpenCode"
        }
    }

    /// The namespace path `search` lists: `tools["t3-code"]`, `tools.opencode`.
    var toolsPath: String {
        switch self {
        case .t3Code: #"tools["t3-code"]"#
        case .openCode: "tools.opencode"
        }
    }

    /// What one unit of work is called in the agent.
    var taskNoun: String {
        switch self {
        case .t3Code: "thread"
        case .openCode: "session"
        }
    }
}

/// An account of a coding agent linked in Executor, as `search` lists it.
struct AgentAccount: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var label: String
}

/// A T3 Code thread or an OpenCode session that builds an app. `status` uses T3 Code's words: OpenCode's busy
/// session reads as "running", an idle one as "idle".
struct AgentTask: Codable, Equatable, Identifiable, Sendable {
    var threadID: String
    var title: String
    var link: URL?
    var status: String
    var createdAt: Date
    /// nil in builds saved before OpenCode existed: those ran in T3 Code.
    var agent: CodingAgent?
    /// The Executor account it was launched with; later calls and the cleanup use it.
    var accountID: String?

    var id: String { threadID }
    var codingAgent: CodingAgent { agent ?? .t3Code }

    /// The status of an OpenCode session that has no prompt yet.
    static let created = "created"
}

/// The owner's choice of agent for complex apps, in app defaults.
struct CodingAgentStore {
    var defaults: UserDefaults = .standard
    private static let key = "CodingAgent"

    func load() -> CodingAgent {
        defaults.string(forKey: Self.key).flatMap(CodingAgent.init(rawValue:)) ?? .t3Code
    }

    func save(_ agent: CodingAgent) {
        defaults.set(agent.rawValue, forKey: Self.key)
    }
}
