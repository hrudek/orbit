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

    @Test func installsBuiltinsOnceAndUpgradesOnNewerVersions() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundled = Fixtures.stepsManifestURL
        #expect(store.installBuiltins(from: [bundled]) == ["steps"])
        #expect(store.installBuiltins(from: [bundled]) == [])

        var newer = try Fixtures.stepsManifest()
        newer.version += 1
        newer.name = "Schritte 2"
        let newerURL = directory.appending(path: "newer.miniapp.json")
        try newer.encoded().write(to: newerURL)
        #expect(store.installBuiltins(from: [newerURL]) == ["steps"])
        #expect(store.manifest(id: "steps")?.name == "Schritte 2")
        #expect(store.installBuiltins(from: [bundled]) == [])
        #expect(store.manifest(id: "steps")?.version == newer.version)
    }

    #if canImport(Darwin)
    @Test func findsBuiltinsInTheBundle() {
        let urls = MiniAppStore.builtinURLs(in: Bundle(for: BundleMarker.self))
        // The test bundle also holds docs/examples/sleep.miniapp.json for the manifest tests.
        #expect(urls.map(\.lastPathComponent).sorted() == ["sleep.miniapp.json", "steps.miniapp.json"])
    }
    #endif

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
