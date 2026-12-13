import Foundation

/// A suggestion under the prompt. A chip with an instruction opens a matching mini-app when one exists and
/// otherwise prefills the field; one without an instruction starts a new mini-app.
struct PromptSuggestion: Identifiable, Sendable {
    let title: String
    let symbol: String
    var instruction: String?
    /// What counts as the mini-app this chip asks for: its usual id, words in its name, and the data it reads.
    var match: Match?

    var id: String { title }

    struct Match: Sendable {
        var ids: Set<String>
        var nameWords: Set<String>
        /// A mini-app that reads only keys under this prefix shows the same thing.
        var bindingPrefix: String
    }

    /// The mini-app this chip would create, if the user already has it: the same id first, then a name with
    /// one of the words, then one that reads only the same data.
    func existingApp(in apps: [MiniAppManifest]) -> MiniAppManifest? {
        guard let match else { return nil }
        if let app = apps.first(where: { match.ids.contains($0.id.lowercased()) }) {
            return app
        }
        if let app = apps.first(where: { app in
            !match.nameWords.isDisjoint(with: Self.words(app.name))
        }) {
            return app
        }
        return apps.first { app in
            !app.dataBindings.isEmpty && app.dataBindings.allSatisfy { $0.hasPrefix(match.bindingPrefix) }
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    static let sleep = PromptSuggestion(
        title: "How did I sleep?", symbol: "moon.stars", instruction: "Show how I slept this week",
        match: Match(ids: ["sleep"], nameWords: ["sleep"], bindingPrefix: "health.sleep."))

    static let steps = PromptSuggestion(
        title: "Steps today", symbol: "figure.walk", instruction: "Show my steps today with a ring toward my goal",
        match: Match(ids: ["steps"], nameWords: ["steps", "step"], bindingPrefix: "health.steps."))

    static let bergsee = [
        PromptSuggestion(title: "New mini-app", symbol: "plus"),
        sleep,
        steps,
    ]

    static let horizon = [
        sleep,
        PromptSuggestion(title: "Build a mini-app", symbol: "sparkles"),
    ]
}
