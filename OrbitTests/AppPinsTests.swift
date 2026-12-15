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

    @Test func pinsAndUnpinsEachPlaceOnItsOwn() throws {
        var pins = AppPins()
        try pins.pin(.miniApp("steps"), to: .dock)
        try pins.pin(.miniApp("sleep"), to: .sidebar)
        try pins.pin(.miniApp("steps"), to: .dock)
        #expect(pins.dock == refs("steps"))
        #expect(pins.sidebar == refs("sleep"))
        #expect(pins.isPinned(.miniApp("steps"), to: .dock) && !pins.isPinned(.miniApp("steps"), to: .sidebar))
        pins.unpin(.miniApp("steps"), from: .dock)
        #expect(pins.dock.isEmpty)
        #expect(pins.sidebar == refs("sleep"))
    }

    @Test func theDockHoldsFour() throws {
        var pins = AppPins()
        for id in ["a", "b", "c", "d"] {
            try pins.pin(.miniApp(id), to: .dock)
        }
        #expect(throws: PinError.dockFull) { try pins.pin(.miniApp("e"), to: .dock) }
        #expect(pins.dock == refs("a", "b", "c", "d"))
        for id in ["a", "b", "c", "d", "e", "f"] {
            try pins.pin(.miniApp(id), to: .sidebar)
        }
        #expect(pins.sidebar.count == 6)
    }

    @Test func keepsPinOrderAndSkipsMissingApps() throws {
        var pins = AppPins()
        try pins.pin(.miniApp("water"), to: .sidebar)
        try pins.pin(.miniApp("gone"), to: .sidebar)
        try pins.pin(PinRef(kind: .shortcut, id: "steps"), to: .sidebar)
        try pins.pin(.miniApp("steps"), to: .sidebar)
        let apps = [try app("steps"), try app("water")]
        // A shortcut with a mini-app's id is a different pin and isn't a mini-app.
        #expect(pins.miniApps(.sidebar, from: apps).map(\.id) == ["water", "steps"])
        pins.move(in: .sidebar, fromOffsets: [3], toOffset: 0)
        #expect(pins.sidebar.map(\.description) == ["miniapp:steps", "miniapp:water", "miniapp:gone", "shortcut:steps"])
        pins.move(in: .sidebar, fromOffsets: [0], toOffset: 4)
        #expect(pins.sidebar.map(\.description) == ["miniapp:water", "miniapp:gone", "shortcut:steps", "miniapp:steps"])
    }

    @Test func pinChangesSayWhatMovedWhere() {
        #expect(PinPlace.dock.confirmation("Steps", pinned: true) == "Pinned “Steps” to Dock")
        #expect(PinPlace.sidebar.confirmation("Steps", pinned: false) == "Unpinned “Steps” from Sidebar")
    }

    @Test func deletingAMiniAppRemovesItsPins() throws {
        var pins = AppPins(dock: refs("steps", "sleep"), sidebar: refs("sleep"))
        pins.remove(.miniApp("sleep"))
        #expect(pins == AppPins(dock: refs("steps"), sidebar: []))
    }

    @Test func savesRefsAsKindAndID() throws {
        let pins = AppPins(dock: refs("steps"), sidebar: [PinRef(kind: .shortcut, id: "focus")])
        let json = String(decoding: try JSONEncoder().encode(pins), as: UTF8.self)
        #expect(json.contains("\"miniapp:steps\"") && json.contains("\"shortcut:focus\""))
        #expect(try JSONDecoder().decode(AppPins.self, from: Data(json.utf8)) == pins)
        #expect(PinRef("miniapp:") == nil)
        #expect(PinRef("widget:steps") == nil)
    }

    @Test func theFirstRunPinsWhatTheDockShowed() throws {
        let store = AppPinStore(defaults: defaults())
        let apps = try ["a", "b", "c", "d", "e"].map(app)
        let widget = try WidgetOnlyTests.fixture()
        #expect(store.load(migrating: [widget] + apps) == AppPins(dock: refs("a", "b", "c", "d"), sidebar: []))
        #expect(store.load(migrating: []) == AppPins(dock: refs("a", "b", "c", "d"), sidebar: []))
        store.save(AppPins(dock: refs("e"), sidebar: refs("a")))
        #expect(store.load(migrating: apps + [try app("f")]) == AppPins(dock: refs("e"), sidebar: refs("a")))
        #expect(AppPinStore(defaults: defaults()).load(migrating: []) == AppPins())
    }
}
