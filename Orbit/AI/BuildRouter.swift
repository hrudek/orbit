import Foundation

/// Where an app build runs: Orbit's own generator, or a T3 Code thread on the owner's server.
enum BuildRoute: String, Codable, Equatable, Sendable {
    case orbit, t3
}

/// Where a build goes and why, for the status sheet and the logs.
struct BuildDecision: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// The request names T3 Code or asks Orbit to build it itself.
        case override
        /// T3 Code is not connected through Executor.
        case t3Unavailable
        /// An edit goes where the app was built.
        case editOfT3App, editOfOrbitApp
        /// The request asks for something bigger: the matched word.
        case bigRequest(String)
        /// The in-app model found it too big and handed it over.
        case model(String)
        /// A simple app or dashboard.
        case simple
        /// The owner switched in the status sheet.
        case switched
        /// Picked up again after Orbit restarted.
        case restored
    }

    var route: BuildRoute
    var reason: Reason
    /// The in-app model may still hand the request to T3 Code.
    var allowsHandOff = false
}

/// Decides per request whether Orbit builds an app itself or hands it to T3 Code. Explicit phrases win, then
/// edits stay where their app was built, then words that ask for a bigger app; the rest starts in Orbit, where
/// the model can still hand it over.
enum BuildRouter {
    static func decide(instruction: String, editing: MiniAppManifest?, editedAppBuiltByT3: Bool, t3Available: Bool) -> BuildDecision {
        guard t3Available else { return BuildDecision(route: .orbit, reason: .t3Unavailable) }
        if let route = override(in: instruction) { return BuildDecision(route: route, reason: .override) }
        if editing != nil {
            return editedAppBuiltByT3 ? BuildDecision(route: .t3, reason: .editOfT3App)
                                      : BuildDecision(route: .orbit, reason: .editOfOrbitApp)
        }
        if MiniAppPrompt.asksForWidgetOnly(instruction) { return BuildDecision(route: .orbit, reason: .simple) }
        if let signal = bigSignal(in: instruction) { return BuildDecision(route: .t3, reason: .bigRequest(signal)) }
        return BuildDecision(route: .orbit, reason: .simple, allowsHandOff: true)
    }

    /// Phrases that keep a build in Orbit; checked first, since they name T3 Code too.
    static let orbitPhrases = [
        "ohne t3", "t3 code ignorieren", "t3 ignorieren", "ignoriere t3", "nicht mit t3", "nicht an t3", "kein t3",
        "selbst bauen", "selber bauen", "baue es selbst", "bau es selbst", "baue selbst", "bau selbst", "in orbit bauen",
        "hier bauen", "without t3", "ignore t3", "not with t3", "no t3", "build it yourself", "build in orbit",
        "build it in orbit", "build it here",
    ]

    /// The route a request names: Orbit for the phrases above, T3 Code whenever it mentions T3 otherwise
    /// ("an T3 Code übergeben", "mit T3 Code bauen", "use T3").
    static func override(in instruction: String) -> BuildRoute? {
        let text = normalized(instruction)
        if orbitPhrases.contains(where: { text.contains($0) }) { return .orbit }
        if text.split(separator: " ").contains("t3") { return .t3 }
        return nil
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

/// The in-app model's answer when a request is too big for it: T3 Code builds it.
struct HandOffToT3: Error, Equatable, Sendable {
    var reason: String
}

/// The words the pill and the status sheets use for where a build runs.
enum BuildStatusText {
    static func title(for route: BuildRoute) -> String {
        route == .t3 ? "Building with T3 Code…" : "Building in Orbit…"
    }

    /// Why it builds there, one line under the title.
    static func explanation(for decision: BuildDecision) -> String {
        switch (decision.route, decision.reason) {
        case (.orbit, .t3Unavailable): "Built right here in Orbit."
        case (.orbit, .editOfOrbitApp): "Orbit made this app, so Orbit changes it."
        case (.orbit, .override), (.orbit, .switched): "Built right here in Orbit, as you asked."
        case (.orbit, .restored): "Built right here in Orbit, picked up again after Orbit restarted."
        case (.orbit, _): "Simple app — built right here in Orbit."
        case (.t3, .editOfT3App): "T3 Code made this app, so T3 Code changes it."
        case (.t3, .override), (.t3, .switched): "T3 Code builds and tests it on your server, as you asked."
        case (.t3, .restored): "T3 Code builds it on your server; Orbit picked it up again after a restart."
        case (.t3, .model(let reason)) where !reason.isEmpty: "Bigger app — T3 Code builds and tests it. \(reason)"
        case (.t3, _): "Bigger app — T3 Code builds and tests it on your server."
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
        route == .t3 ? "terminal" : "sparkles"
    }
}

extension BuildStatusText {
    /// A T3 Code thread's status in a few words.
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
