import Foundation

/// Where an app build runs: Orbit's own generator, or a coding agent on the owner's server. "t3" is the stored
/// value from before OpenCode.
enum BuildRoute: String, Codable, Equatable, Sendable {
    case orbit
    case agent = "t3"
}

/// Where a build goes and why, for the status sheet and the logs.
struct BuildDecision: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// The request asks Orbit to build it itself.
        case override
        /// No coding agent is connected through Executor.
        case agentUnavailable
        /// An edit goes where the app was built.
        case editOfAgentApp, editOfOrbitApp
        /// The request asks for something complex: the matched word.
        case bigRequest(String)
        /// The in-app model found it too complex and handed it over.
        case model(String)
        /// A simple app or dashboard.
        case simple
        /// The owner switched to Orbit in the status sheet.
        case switched
        /// Picked up again after Orbit restarted.
        case restored
    }

    var route: BuildRoute
    var reason: Reason
    /// The in-app model may still hand the request to the coding agent.
    var allowsHandOff = false
}

/// Classifies a requested app as simple, which Orbit's generator builds, or complex, which goes to the coding agent.
/// A request to build it here wins, then edits stay where their app was built, then words that ask for a complex
/// app; the rest starts in Orbit, where the model can still find it too complex and hand it over.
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

    /// Phrases that keep a build in Orbit.
    static let orbitPhrases = [
        "ohne t3", "t3 code ignorieren", "t3 ignorieren", "ignoriere t3", "nicht mit t3", "nicht an t3", "kein t3",
        "ohne opencode", "selbst bauen", "selber bauen", "baue es selbst", "bau es selbst", "baue selbst", "bau selbst",
        "in orbit bauen", "hier bauen", "without t3", "ignore t3", "not with t3", "no t3", "without opencode",
        "build it yourself", "build in orbit", "build it in orbit", "build it here",
    ]

    static func asksToBuildInOrbit(_ instruction: String) -> Bool {
        let text = normalized(instruction)
        return orbitPhrases.contains { text.contains($0) }
    }

    /// Whole words that ask for more than one screen of data: games, external services, multi-screen flows,
    /// larger record keeping.
    static let bigWords: Set<String> = [
        "game", "games", "quiz", "api", "apis", "webhook", "webhooks", "oauth", "backend", "server", "database",
        "integration", "integrations", "multiplayer", "screens", "tabs", "onboarding", "wizard", "crm",
        "inventory", "kanban", "spiel", "spiele", "datenbank", "bildschirme", "inventar", "workflow",
    ]

    /// German stems, matched as word prefixes.
    static let bigStems = ["spiel", "schnittstell", "integrier", "anbind", "verwaltung", "buchhaltung", "mehrstufig"]
    /// German compounds end in these ("Kartenspiel", "Lagerverwaltung"); "Beispiel" is not one.
    static let bigSuffixes = ["spiel", "spiele", "verwaltung", "schnittstelle"]

    static let bigPhrases = [
        "mehrere seiten", "mehrere screens", "mehrere ansichten", "mehrere bildschirme", "multiple screens",
        "several screens", "multiple pages", "login", "anmeldung mit", "sign in with", "home assistant",
    ]

    /// Longer than this many words, a request describes an app the in-app generator does not do well.
    static let longRequestWords = 80

    /// The word or phrase that makes a request big, if any.
    static func bigSignal(in instruction: String) -> String? {
        let text = normalized(instruction)
        let words = text.split(separator: " ").map(String.init)
        if let word = words.first(where: { bigWords.contains($0) }) { return word }
        if let word = words.first(where: { word in
            bigStems.contains { word.hasPrefix($0) }
                || (!word.hasPrefix("beispiel") && bigSuffixes.contains { word.hasSuffix($0) })
        }) {
            return word
        }
        if let phrase = bigPhrases.first(where: { text.contains($0) }) { return phrase }
        if words.count > longRequestWords { return "long request" }
        return nil
    }

    /// Lowercase, letters and digits separated by single spaces.
    static func normalized(_ text: String) -> String {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }
}

/// The in-app model's answer when a request is too complex for it: the coding agent builds it.
struct HandOffToAgent: Error, Equatable, Sendable {
    var reason: String
}

/// The words the pill and the status sheets use for where a build runs.
enum BuildStatusText {
    static func title(for route: BuildRoute, agent: CodingAgent) -> String {
        route == .agent ? "Building with \(agent.title)…" : "Building in Orbit…"
    }

    /// Why it builds there, one line under the title.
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

    /// The pill's short status after the app name.
    static func pillDetail(for state: BuildState) -> String {
        switch state {
        case .done: "is ready"
        case .failed: "· failed"
        case .queued: "· waiting"
        case .paused: "· paused – tap to resume"
        default: "· building"
        }
    }

    /// A failure that says which step failed: "Writing the manifest failed: …".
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
    /// An agent thread's status in a few words.
    static func threadStatus(_ status: String) -> String {
        switch status {
        case "preparing", "queued", "starting": "Starting"
        case "running": "Working"
        case "waiting": "Waiting for an answer in T3 Code"
        case "idle", "completed": "Finished"
        case "interrupted": "Interrupted"
        case "failed": "Failed"
        case "cancelled": "Cancelled"
        default: status
        }
    }
}
