import Foundation
import Testing

struct WatchPayloadTests {
    static func text(_ text: String) -> MiniAppNode {
        MiniAppNode(content: .text(.init(text: text)))
    }

    static func rows(_ count: Int) -> MiniAppNode {
        MiniAppNode(content: .vstack(.init(children: (0..<count).map { text("{query.list.\($0).title}") })))
    }

    static func app(_ id: String, summary: String? = nil, widgets: MiniAppWidgets) throws -> MiniAppManifest {
        var app = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-widget-only.json")))
        app.id = id
        app.name = id
        app.summary = summary
        app.widgets = widgets
        return app
    }

    static func small(_ id: String) throws -> MiniAppManifest {
        try app(id, widgets: MiniAppWidgets(accessoryInline: text(id)))
    }

    /// Over the limit through its Home Screen widgets alone, as real designed widgets are.
    static func largeHomeWidgets() throws -> MiniAppManifest {
        let home = rows(400)
        let widgets = MiniAppWidgets(systemSmall: home, systemMedium: home, systemLarge: home, systemExtraLargePortrait: home,
                                     accessoryCircular: text("{query.usage.1.percent}"), accessoryRectangular: rows(4),
                                     accessoryInline: text("{=state.costs == 0 ? 'on' : 'off'}"),
                                     background: .color(.hex(0x112233)), tapToggle: "costs")
        var app = try app("large", widgets: widgets)
        app.state = ["costs": MiniAppStateSpec(kind: .flag, initial: .bool(false))]
        return app
    }

    func received(_ payload: WatchPayload) throws -> WatchPayload {
        try #require(WatchPayload(context: try payload.context()))
    }

    @Test func appWithLargeHomeScreenWidgetsReachesTheWatchWithTheSameComplications() throws {
        let phone = try Self.largeHomeWidgets()
        #expect(try phone.encoded().count > WatchPayload.byteLimit)
        let sent = WatchPayload(miniApps: [phone], snapshot: DataSnapshot()).trimmed()
        #expect(sent.leftOut.isEmpty)
        #expect(try sent.payload.miniApps[0].encoded(pretty: false).count < 4_000)

        var expected = phone
        expected.widgets = MiniAppWidgets(accessoryCircular: phone.widgets.accessoryCircular,
                                          accessoryRectangular: phone.widgets.accessoryRectangular,
                                          accessoryInline: phone.widgets.accessoryInline)
        #expect(try received(sent.payload).miniApps == [expected])
    }

    @Test func appWithOnlyHomeScreenWidgetsStaysInTheComplicationPicker() throws {
        let home = try Self.app("home", widgets: MiniAppWidgets(systemLarge: Self.rows(400)))
        let sent = try received(WatchPayload(miniApps: [home], snapshot: DataSnapshot()).trimmed().payload)
        #expect(MiniAppPicker.candidates(sent.miniApps).map(\.id) == ["home"])
        #expect(MiniAppWidgetFamily.allCases.filter(\.isAccessory).allSatisfy { sent.miniApps[0].widgets.layout(for: $0) == nil })
        #expect(try sent.miniApps[0].encoded(pretty: false).count < 1_000)

        let none = try Self.app("none", widgets: MiniAppWidgets())
        #expect(MiniAppPicker.candidates(WatchPayload(miniApps: [none], snapshot: DataSnapshot()).miniApps).isEmpty)
    }

    @Test(arguments: 0..<3) func onlyTheTooLargeAppIsLeftOut(position: Int) throws {
        var apps = [try Self.small("a"), try Self.small("b")]
        apps.insert(try Self.app("big", summary: String(repeating: "x", count: WatchPayload.byteLimit),
                                 widgets: MiniAppWidgets(accessoryInline: Self.text("big"))), at: position)
        let sent = WatchPayload(miniApps: apps, snapshot: DataSnapshot()).trimmed()
        #expect(sent.payload.miniApps.map(\.id) == ["a", "b"])
        #expect(sent.leftOut == ["big"])
    }

    @Test func theAppWithTheMostValuesIsLeftOutWithThem() throws {
        var apps = [try Self.small("a"), try Self.small("b"), try Self.small("c")]
        apps[0].queries = try QueryFixtures.manifest(id: "a", queries: #"{"list": {"source": "calendar"}}"#).queries
        let key = MiniAppQueries.storedPrefix + "a.list.1.title"
        let values = DataSnapshot(points: [key: DataPoint(.text(String(repeating: "x", count: WatchPayload.byteLimit)), updatedAt: .now)])
        let sent = WatchPayload(miniApps: apps, snapshot: values).trimmed()
        #expect(sent.payload.miniApps.map(\.id) == ["b", "c"])
        #expect(sent.leftOut == ["a"])
        #expect(sent.payload.snapshot.points.isEmpty)
    }

    @Test func ofEquallyLargeAppsTheLastIsLeftOut() throws {
        let apps = try ["a", "b", "c"].map(Self.small)
        let limit = WatchPayload(miniApps: Array(apps.prefix(2)), snapshot: DataSnapshot()).byteCount
        let sent = WatchPayload(miniApps: apps, snapshot: DataSnapshot()).trimmed(toBytes: limit)
        #expect(sent.payload.miniApps.map(\.id) == ["a", "b"])
        #expect(sent.leftOut == ["c"])
    }

    /// An older phone sends whole, pretty-printed manifests; the watch compares what it receives with what it stored.
    @Test func manifestsFromAnOlderPhoneAreStoredOnceAndThenUnchanged() throws {
        let directory = Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MiniAppStore(directory: directory)
        let phone = try Self.largeHomeWidgets()
        let snapshot = try SnapshotStore.encoder.encode(DataSnapshot())
        let old = try #require(WatchPayload(context: ["miniApps": [try phone.encoded()], "snapshot": snapshot]))
        try store.replaceAll(with: old.miniApps)
        #expect(store.all() == old.miniApps)
        #expect(try received(WatchPayload(miniApps: [phone], snapshot: DataSnapshot())).miniApps == store.all())
    }

    @Test func sendingTheSameAppsEncodesTheSameBytes() throws {
        let payload = WatchPayload(miniApps: [try Self.largeHomeWidgets(), try Fixtures.stepsManifest()], snapshot: DataSnapshot())
        let first = try #require(try payload.trimmed().payload.context()["miniApps"] as? [Data])
        #expect(try payload.trimmed().payload.context()["miniApps"] as? [Data] == first)
    }
}
