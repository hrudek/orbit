import Foundation
import Testing

struct StoreTests {
    let directory = Fixtures.temporaryDirectory()

    var store: MiniAppStore {
        MiniAppStore(directory: directory.appending(path: "MiniApps"))
    }

    @Test func saveLoadDeleteRoundTrip() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let steps = try Fixtures.stepsManifest()
        var other = steps
        other.id = "alpha"
        other.name = "Alpha"

        #expect(store.all().isEmpty)
        try store.save(steps)
        try store.save(other)
        #expect(store.manifest(id: "steps") == steps)
        #expect(store.all().map(\.id) == ["alpha", "steps"])

        try store.delete(id: "alpha")
        #expect(store.all() == [steps])
        #expect(store.manifest(id: "alpha") == nil)
    }

    @Test func rejectsIDsThatAreNotFileNames() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var manifest = try Fixtures.stepsManifest()
        manifest.id = "../escape"
        #expect(throws: MiniAppFormatError.invalidID("../escape")) { try store.save(manifest) }
        #expect(store.manifest(id: "../escape") == nil)
    }

    @Test func skipsFilesThatDoNotDecode() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.save(Fixtures.stepsManifest())
        try Data("{}".utf8).write(to: store.directory.appending(path: "broken.json"))
        #expect(store.all().map(\.id) == ["steps"])
    }

    @Test func replaceAllMirrorsTheGivenManifests() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let steps = try Fixtures.stepsManifest()
        var stale = steps
        stale.id = "stale"
        try store.save(stale)
        try store.replaceAll(with: [steps])
        #expect(store.all() == [steps])
        try store.replaceAll(with: [])
        #expect(store.all().isEmpty)
    }

    @Test func demoModeInstallsFixturesOnlyWhenAFolderIsGiven() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = try #require(UserDefaults(suiteName: "orbit-tests-\(UUID().uuidString)"))
        store.installDemoMiniApps(defaults: defaults)
        #expect(store.all().isEmpty)

        let fixtures = MiniAppStore(directory: directory.appending(path: "Fixtures"))
        try fixtures.save(Fixtures.stepsManifest())
        defaults.set(fixtures.directory.path, forKey: "OrbitDemoMiniApps")
        store.installDemoMiniApps(defaults: defaults)
        #expect(store.all().map(\.id) == ["steps"])
    }

    @Test func updateDropsTheUneditedFormerBuiltinAndKeepsAnEditedOne() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(LegacyBuiltins.steps.name == "Schritte")
        #expect(LegacyBuiltins.steps.version == 1)
        #expect(LegacyBuiltins.removeUnedited(from: store).isEmpty)

        try store.save(LegacyBuiltins.steps)
        #expect(LegacyBuiltins.removeUnedited(from: store) == ["steps"])
        #expect(store.manifest(id: "steps") == nil)

        var edited = LegacyBuiltins.steps
        edited.name = "Meine Schritte"
        edited.version = 2
        try store.save(edited)
        #expect(LegacyBuiltins.removeUnedited(from: store).isEmpty)
        #expect(store.manifest(id: "steps") == edited)

        // Executor's English steps replaces nothing on a later launch.
        let synced = try Fixtures.stepsManifest()
        try store.save(synced)
        #expect(LegacyBuiltins.removeUnedited(from: store).isEmpty)
        #expect(store.manifest(id: "steps") == synced)
    }

    @Test func watchPayloadRoundTripsThroughTheApplicationContext() throws {
        let now = Fixtures.date("2026-12-12T14:05:00Z")
        let payload = WatchPayload(miniApps: [try Fixtures.stepsManifest()], snapshot: DataSnapshot(points: DataSnapshot.steps(6_843, at: now)))
        #expect(WatchPayload(context: try payload.context()) == payload)
        #expect(WatchPayload(context: [:]) == nil)
    }

    @Test func watchPayloadKeepsOnlyBoundValuesAndWhatFits() throws {
        let now = Fixtures.date("2026-12-12T14:05:00Z")
        let steps = try Fixtures.stepsManifest()
        let sleep = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/sleep.miniapp.json")))
        var points = DataSnapshot.steps(6_843, at: now)
        points["calendar.next.title"] = DataPoint(.text("Unrelated"), updatedAt: now)
        let payload = WatchPayload(miniApps: [steps, sleep], snapshot: DataSnapshot(points: points))

        let all = payload.trimmed()
        #expect(all.leftOut.isEmpty)
        #expect(all.payload.miniApps == [steps, sleep])
        #expect(all.payload.snapshot.points["calendar.next.title"] == nil)
        #expect(all.payload.snapshot.points[DataKey.stepsToday] != nil)

        let small = payload.trimmed(toBytes: try steps.encoded().count + 2_000)
        #expect(small.payload.miniApps == [steps])
        #expect(small.leftOut == ["Sleep"])
    }

    @Test func snapshotRoundTrip() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshots = SnapshotStore(url: directory.appending(path: "snapshot.json"))
        #expect(snapshots.load() == DataSnapshot())

        let now = Fixtures.date("2026-12-12T14:05:00Z")
        let snapshot = DataSnapshot(points: [
            DataKey.stepsToday: DataPoint(.number(6843), updatedAt: now, expiresAt: Fixtures.date("2026-12-12T23:00:00Z")),
            DataKey.stepsUpdated: DataPoint(.date(now), updatedAt: now),
            "note": DataPoint(.text("hallo"), updatedAt: now),
        ])
        try snapshots.save(snapshot)
        #expect(snapshots.load() == snapshot)
    }
}

struct WidgetReloadPolicyTests {
    let policy = WidgetReloadPolicy(minimumInterval: 900)
    let start = Fixtures.date("2026-12-12T10:00:00Z")

    func snapshot(steps: Double) -> DataSnapshot {
        DataSnapshot(points: [
            DataKey.stepsToday: DataPoint(.number(steps), updatedAt: start),
            DataKey.stepsGoal: DataPoint(.number(10_000), updatedAt: start),
        ])
    }

    @Test func reloadsFirstTime() {
        #expect(policy.shouldReload(from: nil, at: nil, to: snapshot(steps: 1), now: start))
    }

    @Test func skipsUnchangedData() {
        let later = start.addingTimeInterval(3600)
        var touched = snapshot(steps: 100)
        touched.merge([DataKey.stepsUpdated: DataPoint(.date(later), updatedAt: later)])
        #expect(!policy.shouldReload(from: snapshot(steps: 100), at: start, to: touched, now: later, force: true))
    }

    @Test func throttlesChangesWithinTheInterval() {
        let old = snapshot(steps: 100)
        #expect(!policy.shouldReload(from: old, at: start, to: snapshot(steps: 200), now: start.addingTimeInterval(60)))
        #expect(policy.shouldReload(from: old, at: start, to: snapshot(steps: 200), now: start.addingTimeInterval(900)))
        #expect(policy.shouldReload(from: old, at: start, to: snapshot(steps: 200), now: start.addingTimeInterval(60), force: true))
    }

    @Test func reloadsWhenTheGoalIsReached() {
        let soon = start.addingTimeInterval(60)
        #expect(policy.shouldReload(from: snapshot(steps: 9990), at: start, to: snapshot(steps: 10_010), now: soon))
        #expect(!policy.shouldReload(from: snapshot(steps: 10_010), at: start, to: snapshot(steps: 10_100), now: soon))
    }
}
