import Foundation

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

    var toolsPath: String {
        switch self {
        case .t3Code: #"tools["t3-code"]"#
        case .openCode: "tools.opencode"
        }
    }

    var taskNoun: String {
        switch self {
        case .t3Code: "thread"
        case .openCode: "session"
        }
    }
}

struct AgentAccount: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var label: String
}

struct AgentTask: Codable, Equatable, Sendable {
    var threadID: String
    var title: String
    var link: URL?
    var status: String
    var createdAt: Date
    var agent: CodingAgent?
    var accountID: String?

    var codingAgent: CodingAgent { agent ?? .t3Code }

    static let created = "created"
}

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
