import Foundation
import Testing

struct WidgetTapToggleTests {
    static func fixture(initial: Bool? = false) throws -> MiniAppManifest {
        var manifest = try WidgetOnlyTests.fixture("v2-tap-toggle.json")
        manifest.state?["goal"]?.initial = initial.map(ActionValue.bool)
        return manifest
    }

    static func shownTexts(_ manifest: MiniAppManifest, in store: MiniAppStateStore) -> [String] {
        let snapshot = DataSnapshot().with(state: store.load(manifest.id), specs: manifest.state)
        let context = DataContext(snapshot: snapshot, date: .now)
        return (manifest.widgets.systemSmall?.children ?? [])
            .filter { context.shows($0.when) }
            .compactMap { if case .text(let text) = $0.content { text.text } else { nil } }
    }

    @Test(arguments: [nil, false, true])
    func eachTapShowsTheOtherView(initial: Bool?) throws {
        let manifest = try Self.fixture(initial: initial)
        let store = MiniAppStateStore(directory: Fixtures.temporaryDirectory())
        let steps = ["{health.steps.today:number} steps"], goal = ["Goal {health.steps.goal:number}"]
        let (first, second) = initial == true ? (goal, steps) : (steps, goal)
        #expect(Self.shownTexts(manifest, in: store) == first)
        try store.flipTapToggle(of: manifest)
        #expect(Self.shownTexts(manifest, in: store) == second)
        try store.flipTapToggle(of: manifest)
        #expect(Self.shownTexts(manifest, in: store) == first)
    }

    @Test func aManifestWithoutTapToggleWritesNothing() throws {
        var manifest = try Self.fixture()
        manifest.widgets.tapToggle = nil
        let store = MiniAppStateStore(directory: Fixtures.temporaryDirectory())
        try store.flipTapToggle(of: manifest)
        #expect(store.ids().isEmpty)
    }

    @Test func flipsKeepWhatAnotherProcessWrote() throws {
        let manifest = try Self.fixture()
        let directory = Fixtures.temporaryDirectory()
        let app = MiniAppStateStore(directory: directory), widget = MiniAppStateStore(directory: directory)
        let specs = ["goal": MiniAppStateSpec(kind: .flag), "count": MiniAppStateSpec(kind: .number)]
        DispatchQueue.concurrentPerform(iterations: 100) { index in
            if index.isMultiple(of: 2) {
                try? widget.flipTapToggle(of: manifest)
            } else {
                try? app.update(manifest.id) { try $0.apply("state.increment", ["state": .text("count")], specs: specs) }
            }
        }
        #expect(app.load(manifest.id).values == ["goal": .flag(false), "count": .number(50)])
    }

    @Test func tapToggleSurvivesEncoding() throws {
        let manifest = try Self.fixture()
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
        #expect(manifest.widgets.tapToggle == "goal" && manifest.widgets.families == [.systemSmall])
    }
}
