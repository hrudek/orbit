import Foundation
import Testing

struct PromptSuggestionTests {
    private func app(id: String, name: String, bindings: [String]) throws -> MiniAppManifest {
        var app = try Fixtures.stepsManifest()
        app.id = id
        app.name = name
        app.dataBindings = bindings
        return app
    }

    @Test func opensTheMiniAppWithTheSameID() throws {
        let steps = try Fixtures.stepsManifest()
        let other = try app(id: "water", name: "Water", bindings: ["health.water.today"])
        #expect(PromptSuggestion.steps.existingApp(in: [other, steps])?.id == "steps")
    }

    @Test func matchesANameOrTheSameData() throws {
        let named = try app(id: "my-sleep", name: "Sleep tracker", bindings: ["health.heartRate.latest"])
        #expect(PromptSuggestion.sleep.existingApp(in: [named])?.id == "my-sleep")
        let sameData = try app(id: "nights", name: "Nights", bindings: ["health.sleep.asleep", "health.sleep.deep"])
        #expect(PromptSuggestion.sleep.existingApp(in: [sameData])?.id == "nights")
        let walking = try app(id: "walk", name: "Daily Steps", bindings: ["health.distance.today"])
        #expect(PromptSuggestion.steps.existingApp(in: [walking])?.id == "walk")
    }

    @Test func keepsTheCreatePromptWithoutAMatch() throws {
        // Reading steps among other data is a different mini-app; "Asleep" is not the word "sleep".
        let mixed = try app(id: "activity", name: "Activity", bindings: ["health.steps.today", "health.energy.today"])
        let asleep = try app(id: "naps", name: "Asleep?", bindings: [])
        #expect(PromptSuggestion.steps.existingApp(in: [mixed]) == nil)
        #expect(PromptSuggestion.sleep.existingApp(in: [asleep]) == nil)
        #expect(PromptSuggestion.sleep.existingApp(in: []) == nil)
        #expect(PromptSuggestion.bergsee[0].existingApp(in: [try Fixtures.stepsManifest()]) == nil)
    }
}
