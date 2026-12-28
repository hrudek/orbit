import Foundation
import Testing

struct AppPinsTests {
    private func app(_ id: String) throws -> MiniAppManifest {
        var app = try Fixtures.stepsManifest()
        app.id = id
        app.name = id.capitalized
        return app
    }

    private func refs(_ ids: String...) -> [PinRef] {
        ids.map(PinRef.miniApp)
    }

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "orbit-pins-\(UUID().uuidString)")!
    }

    @Test func theLibraryShowsTheOldDockThenTheOldSidebarOnce() {
        let pins = AppPins(dock: refs("steps", "sleep"), sidebar: refs("water", "steps"))
        #expect(pins.library == refs("steps", "sleep", "water"))
    }

    @Test func pinsAreUnlimitedAndLeaveTheOldDockAsItWas() throws {
        var pins = AppPins(dock: refs("a", "b", "c", "d"))
        for id in ["e", "a", "f", "g", "e"] { try pins.pin(.miniApp(id)) }
        #expect(pins == AppPins(dock: refs("a", "b", "c", "d"), sidebar: refs("e", "f", "g")))
    }

    @Test func unpinningRemovesAnAppFromBothLists() {
        var pins = AppPins(dock: refs("steps", "sleep"), sidebar: refs("sleep"))
        pins.unpin(.miniApp("sleep"))
        #expect(pins == AppPins(dock: refs("steps"), sidebar: []))
        #expect(!pins.isPinned(.miniApp("sleep")) && pins.isPinned(.miniApp("steps")))
    }

    @Test func keepsPinOrderAndSkipsMissingApps() throws {
        let pins = AppPins(sidebar: refs("water", "gone") + [PinRef(kind: .shortcut, id: "steps")] + refs("steps"))
        let apps = [try app("steps"), try app("water")]
        #expect(pins.apps(miniApps: apps, shortcuts: []).map(\.ref.id) == ["water", "steps"])
    }

    @Test func savesRefsAsKindAndID() throws {
        let pins = AppPins(dock: refs("steps"), sidebar: [PinRef(kind: .shortcut, id: "focus")])
        let json = String(decoding: try JSONEncoder().encode(pins), as: UTF8.self)
        #expect(json.contains("\"dock\":[\"miniapp:steps\"]") && json.contains("\"sidebar\":[\"shortcut:focus\"]"))
        #expect(try JSONDecoder().decode(AppPins.self, from: Data(json.utf8)) == pins)
        #expect(PinRef("miniapp:") == nil)
        #expect(PinRef("widget:steps") == nil)
    }

    @Test func theFirstRunPinsFourApps() throws {
        let store = AppPinStore(defaults: defaults())
        let apps = try ["a", "b", "c", "d", "e"].map(app)
        let widget = try WidgetOnlyTests.fixture()
        #expect(store.load(migrating: [widget] + apps) == AppPins(dock: refs("a", "b", "c", "d"), sidebar: []))
        #expect(store.load(migrating: []) == AppPins(dock: refs("a", "b", "c", "d"), sidebar: []))
        store.save(AppPins(dock: refs("e"), sidebar: refs("a")))
        #expect(store.load(migrating: apps + [try app("f")]) == AppPins(dock: refs("e"), sidebar: refs("a")))
        #expect(AppPinStore(defaults: defaults()).load(migrating: []) == AppPins())
    }

    @Test func loadingRemovesStoredWidgetPins() throws {
        let store = AppPinStore(defaults: defaults())
        let widget = try WidgetOnlyTests.fixture()
        store.save(AppPins(dock: refs("a", widget.id), sidebar: refs(widget.id)))
        #expect(store.load(migrating: [widget]) == AppPins(dock: refs("a"), sidebar: []))
        #expect(store.load(migrating: []) == AppPins(dock: refs("a"), sidebar: []))
    }
}
