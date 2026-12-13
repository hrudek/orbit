import Foundation
import Testing

struct MiniAppPinsTests {
    private func app(_ id: String) throws -> MiniAppManifest {
        var app = try Fixtures.stepsManifest()
        app.id = id
        app.name = id.capitalized
        return app
    }

    private func defaults() -> UserDefaults {
        let name = "orbit-pins-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func pinsAndUnpinsEachPlaceOnItsOwn() throws {
        var pins = MiniAppPins()
        try pins.pin("steps", to: .dock)
        try pins.pin("sleep", to: .sidebar)
        try pins.pin("steps", to: .dock)
        #expect(pins.dock == ["steps"])
        #expect(pins.sidebar == ["sleep"])
        #expect(pins.isPinned("steps", to: .dock) && !pins.isPinned("steps", to: .sidebar))
        pins.unpin("steps", from: .dock)
        #expect(pins.dock.isEmpty)
        #expect(pins.sidebar == ["sleep"])
    }

    @Test func theDockHoldsFour() throws {
        var pins = MiniAppPins()
        for id in ["a", "b", "c", "d"] {
            try pins.pin(id, to: .dock)
        }
        #expect(throws: PinError.dockFull) { try pins.pin("e", to: .dock) }
        #expect(pins.dock == ["a", "b", "c", "d"])
        for id in ["a", "b", "c", "d", "e", "f"] {
            try pins.pin(id, to: .sidebar)
        }
        #expect(pins.sidebar.count == 6)
    }

    @Test func keepsPinOrderAndSkipsMissingApps() throws {
        var pins = MiniAppPins()
        try pins.pin("water", to: .sidebar)
        try pins.pin("gone", to: .sidebar)
        try pins.pin("steps", to: .sidebar)
        let apps = [try app("steps"), try app("water")]
        #expect(pins.apps(.sidebar, from: apps).map(\.id) == ["water", "steps"])
        pins.move(in: .sidebar, fromOffsets: [2], toOffset: 0)
        #expect(pins.sidebar == ["steps", "water", "gone"])
        pins.move(in: .sidebar, fromOffsets: [0], toOffset: 3)
        #expect(pins.sidebar == ["water", "gone", "steps"])
    }

    @Test func deletingAMiniAppRemovesItsPins() throws {
        var pins = MiniAppPins(dock: ["steps", "sleep"], sidebar: ["sleep"])
        pins.remove("sleep")
        #expect(pins == MiniAppPins(dock: ["steps"], sidebar: []))
    }

    @Test func theFirstRunPinsWhatTheDockShowed() throws {
        let defaults = defaults()
        let store = MiniAppPinStore(defaults: defaults)
        let apps = try ["a", "b", "c", "d", "e"].map(app)
        #expect(store.load(migrating: apps) == MiniAppPins(dock: ["a", "b", "c", "d"], sidebar: []))
        // Later runs keep what the user chose; new mini-apps are not pinned on their own.
        store.save(MiniAppPins(dock: ["e"], sidebar: ["a"]))
        #expect(store.load(migrating: apps + [try app("f")]) == MiniAppPins(dock: ["e"], sidebar: ["a"]))
        #expect(MiniAppPinStore(defaults: self.defaults()).load(migrating: []) == MiniAppPins())
    }
}
