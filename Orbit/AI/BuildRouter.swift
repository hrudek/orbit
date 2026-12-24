import Foundation

enum BuildRoute: String, Codable, Equatable, Sendable {
    case orbit
    case agent = "t3"
}

struct BuildDecision: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case override
        case chosen
        case agentUnavailable
        case editOfAgentApp, editOfOrbitApp
        case bigRequest(String)
        case model(String)
        case simple
        case switched
        case restored
    }

    var route: BuildRoute
    var reason: Reason
    var allowsHandOff = false
}

enum BuildRouter {
    static func decide(instruction: String, editing: MiniAppManifest?, editedAppBuiltByAgent: Bool, agentAvailable: Bool) -> BuildDecision {
        guard agentAvailable else { return BuildDecision(route: .orbit, reason: .agentUnavailable) }
        if asksToBuildInOrbit(instruction) { return BuildDecision(route: .orbit, reason: .override) }
        if editing != nil {
            return editedAppBuiltByAgent ? BuildDecision(route: .agent, reason: .editOfAgentApp)
                                         : BuildDecision(route: .orbit, reason: .editOfOrbitApp)
        }
        if MiniAppPrompt.asksForWidgetOnly(instruction) { return BuildDecision(route: .orbit, reason: .simple) }
        if let signal = bigSignal(in: instruction) { return BuildDecision(route: .agent, reason: .bigRequest(signal)) }
        return BuildDecision(route: .orbit, reason: .simple, allowsHandOff: true)
    }

    static let orbitPhrases = ["without t3", "ignore t3", "not with t3", "no t3", "without opencode",

        "build it yourself", "build in orbit", "build it in orbit", "build it here"] + germanOrbitPhrases

    static let germanOrbitPhrases: [String] = ["ohne t3", "t3 code ignorieren", "t3 ignorieren", "ignoriere t3",

        "nicht mit t3", "nicht an t3", "kein t3", "ohne opencode", "selbst bauen", "selber bauen", "baue es selbst",

        "bau es selbst", "baue selbst", "bau selbst", "in orbit bauen", "hier bauen"]

    static func asksToBuildInOrbit(_ instruction: String) -> Bool {
        let text = normalized(instruction)
        return orbitPhrases.contains { text.contains($0) }
    }

    static let bigWords: Set<String> = Set(["game", "games", "quiz", "api", "apis", "webhook", "webhooks", "oauth",

        "backend", "server", "database", "integration", "integrations", "multiplayer", "screens", "tabs",

        "onboarding", "wizard", "crm", "inventory", "kanban", "workflow"]).union(germanBigWords)

    static let germanBigWords: Set<String> = ["spiel", "spiele", "datenbank", "bildschirme", "inventar"]

    static let germanBigStems: [String] = ["spiel", "schnittstell", "integrier", "anbind", "verwaltung",

        "buchhaltung", "mehrstufig"]
    static let germanBigSuffixes: [String] = ["spiel", "spiele", "verwaltung", "schnittstelle"]

    static let bigPhrases = ["multiple screens", "several screens", "multiple pages", "login", "sign in with",

        "home assistant"] + germanBigPhrases

    static let germanBigPhrases: [String] = ["mehrere seiten", "mehrere screens", "mehrere ansichten",

        "mehrere bildschirme", "anmeldung mit"]

    static let longRequestWords = 80

    static func bigSignal(in instruction: String) -> String? {
        let text = normalized(instruction)
        let words = text.split(separator: " ").map(String.init)
        if let word = words.first(where: { bigWords.contains($0) }) { return word }
        if let word = words.first(where: { word in
            germanBigStems.contains { word.hasPrefix($0) }
                || (!word.hasPrefix("beispiel") && germanBigSuffixes.contains { word.hasSuffix($0) })
        }) {
            return word
        }
        if let phrase = bigPhrases.first(where: { text.contains($0) }) { return phrase }
        if words.count > longRequestWords { return "long request" }
        return nil
    }

    static func normalized(_ text: String) -> String {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }
}

struct HandOffToAgent: Error, Equatable, Sendable {
    var reason: String
}

enum BuildStatusText {
    static func title(for route: BuildRoute, agent: CodingAgent) -> String {
        route == .agent ? "Building with \(agent.title)…" : "Building in Orbit…"
    }

    static func explanation(for decision: BuildDecision, agent: CodingAgent) -> String {
        let name = agent.title
        return switch (decision.route, decision.reason) {
        case (.orbit, .agentUnavailable): "Built right here in Orbit."
        case (.orbit, .editOfOrbitApp): "Orbit made this app, so Orbit changes it."
        case (.orbit, .override), (.orbit, .switched): "Built right here in Orbit, as you asked."
        case (.orbit, .restored): "Built right here in Orbit, picked up again after Orbit restarted."
        case (.orbit, _): "Simple app — built right here in Orbit."
        case (.agent, .editOfAgentApp): "A coding agent made this app, so \(name) changes it."
        case (.agent, .restored): "\(name) builds it on your server; Orbit picked it up again after a restart."
        case (.agent, .model(let reason)) where !reason.isEmpty: "Complex app — \(name) builds and tests it. \(reason)"
        case (.agent, _): "Complex app — \(name) builds and tests it on your server."
        }
    }

    static func pillDetail(for state: BuildState) -> String {
        switch state {
        case .done: "is ready"
        case .failed: "· failed"
        case .queued: "· waiting"
        case .paused: "· paused – tap to resume"
        default: "· building"
        }
    }

    static func failure(step: BuildState, message: String) -> String {
        let what = switch step {
        case .writing: "Writing the app"
        case .validating: "Checking the app"
        case .dataAccess: "Checking data access"
        case .adding: "Saving the app"
        default: "The build"
        }
        return "\(what) failed: \(message)"
    }

    static func symbol(for route: BuildRoute?) -> String {
        route == .agent ? "terminal" : "sparkles"
    }
}

extension BuildStatusText {
    static func threadStatus(_ status: String) -> String {
        switch status {
        case "preparing", "queued", "starting": "Starting"
        case "running": "Working"
        case "waiting": "Waiting for an answer"
        case "idle", "completed": "Checking for the app…"
        case "interrupted": "Interrupted"
        case "failed": "Failed"
        case "cancelled": "Cancelled"
        default: status
        }
    }
}
