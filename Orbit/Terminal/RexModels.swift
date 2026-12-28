import Foundation

enum RexError: Error, Equatable, Sendable {
    /// The host has no Rex, or no way to reach its socket.
    case notInstalled
    /// Rex is installed but no server runs. Orbit never starts one.
    case notRunning
    /// The server answered the connection with this HTTP status instead of accepting it.
    case refused(status: Int)
    /// Client and server share no API revision.
    case incompatible(String)
    case unexpectedAnswer
    /// Not connected; nothing was sent.
    case offline
    /// The connection dropped before the answer. The server may have done what was asked.
    case interrupted
    case timedOut
    case server(code: String, message: String, status: Int)
    /// This client already shows the block; a server allows one stream per client and block.
    case alreadyAttached

    var needsUser: Bool {
        switch self {
        case .notInstalled, .refused, .incompatible: true
        default: false
        }
    }
}

extension RexError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notInstalled: "Rex is not installed on this machine."
        case .notRunning: "No Rex server is running on this machine."
        case .refused(let status): "The Rex server refused the connection (\(status))."
        case .incompatible(let reason): "This Rex server does not match this version of Orbit: \(reason)"
        case .unexpectedAnswer: "The Rex server sent an unexpected answer."
        case .offline: "Not connected to the Rex server."
        case .interrupted: "The connection to the Rex server dropped."
        case .timedOut: "The Rex server did not answer in time."
        case .server(_, let message, _): message
        case .alreadyAttached: "This terminal is already open."
        }
    }
}

struct RexServerInfo: Equatable, Sendable {
    /// Such as `1.1.0`; nil when the server does not say.
    var version: String?
    /// The API revision both sides speak on this connection.
    var revision: Int
}

struct RexSession: Equatable, Identifiable, Sendable {
    var id: String
    var label: String
    var windows: [RexWindow]
}

struct RexWindow: Equatable, Identifiable, Sendable {
    var id: String
    var label: String
    var isActive: Bool
    var blocks: [RexBlock]
}

struct RexBlock: Equatable, Identifiable, Sendable {
    enum State: Equatable, Sendable {
        case available
        case starting
        case unavailable(reason: String)
    }

    /// What the program in the terminal reports about itself (OSC 7501).
    enum Program: String, Sendable {
        case idle, working, done, blocked, error
    }

    var id: String
    var label: String
    /// As the program in it last set; nil when it set none.
    var title: String?
    var isTerminal: Bool
    var isFocused: Bool
    var state: State
    var program: Program?
}

struct RexBlockAddress: Hashable, Sendable {
    var session: RexSession.ID
    var block: RexBlock.ID
}

struct RexSize: Equatable, Sendable {
    var columns: Int
    var rows: Int
}

extension RexSession {
    /// Reads the result of `session.view`. A layer, state or kind this version does not know is shown as a normal one.
    init(id: String, label: String, view: JSONValue) {
        self.id = id
        self.label = view["label"]?.string ?? label
        let active = view["active_window_id"]?.string
        windows = (view["windows"]?.array ?? []).compactMap { window in
            guard let id = window["window_id"]?.string else { return nil }
            let focused = window["focused_block_id"]?.string
            let blocks = (window["layers"]?.array ?? []).flatMap { $0["blocks"]?.array ?? [] }
            return RexWindow(id: id, label: window["label"]?.string ?? "", isActive: id == active,
                             blocks: blocks.compactMap { RexBlock(json: $0, focused: focused) })
        }
    }
}

extension RexBlock {
    static let terminal = "com.superlogical.terminal"

    init?(json: JSONValue, focused: String?) {
        guard let id = json["block_id"]?.string else { return nil }
        self.id = id
        label = json["label"]?.string ?? ""
        // Older servers do not list the kinds of interface.
        isTerminal = json["ui"]?.array.map { $0.contains("terminal") } ?? (json["creator_name"]?.string == Self.terminal)
        isFocused = id == focused
        state = switch json["availability"] {
        case nil, .null?: .available
        case let value? where value["state"]?.string == "starting": .starting
        case let value?: .unavailable(reason: value["message"]?.string ?? value["reason"]?.string ?? "")
        }
    }

    /// The root record speaks for the terminal; without one, the most urgent of the others does.
    static func program(records: JSONValue?) -> Program? {
        let records = records?.array ?? []
        func state(_ record: JSONValue) -> Program { record["state"]?.string.flatMap(Program.init(rawValue:)) ?? .idle }
        if let root = records.first(where: { ($0["id"]?.string ?? "").isEmpty }) { return state(root) }
        let states = records.map(state)
        return [.blocked, .error, .working, .done, .idle].first(where: states.contains)
    }
}
