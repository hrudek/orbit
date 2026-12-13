import Foundation
import Testing

struct MiniAppSyncTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "orbit-sync-\(UUID().uuidString)", directoryHint: .isDirectory)
    var store: MiniAppStore { MiniAppStore(directory: directory.appending(path: "MiniApps", directoryHint: .isDirectory)) }
    var stateStore: ExecutorSyncStateStore { ExecutorSyncStateStore(url: directory.appending(path: "executor-sync.json")) }
    var applier: MiniAppSyncApplier { MiniAppSyncApplier(store: store, builtinIDs: ["steps"]) }

    static func manifest(_ id: String, name: String = "Hallo", version: Int = 1) -> JSONValue {
        let json = AIFixtures.manifestJSON
            .replacingOccurrences(of: #""id": "hello""#, with: #""id": "\#(id)""#)
            .replacingOccurrences(of: #""name": "Hallo""#, with: #""name": "\#(name)""#)
            .replacingOccurrences(of: #""version": 1"#, with: #""version": \#(version)"#)
        return try! JSONValue.decode(Data(json.utf8))
    }

    static func put(_ id: String, revision: Int, name: String = "Hallo", version: Int = 1) -> MiniAppChangeSet.Change {
        .init(id: id, revision: revision, deleted: false, source: "t3-code thread x", manifest: manifest(id, name: name, version: version))
    }

    static func delete(_ id: String, revision: Int) -> MiniAppChangeSet.Change {
        .init(id: id, revision: revision, deleted: true)
    }

    @Test func parsesTheChangesAnswer() throws {
        let json = try JSONValue.decode(Data("""
        {"revision": 9, "changes": [
          {"id": "hallo-orbit", "name": "Hallo Orbit", "version": 1, "revision": 3, "source": "claude-code", "deleted": false,
           "manifest": {"formatVersion": 1, "id": "hallo-orbit"}},
          {"id": "e2e-test-2", "revision": 5, "updatedAt": "2026-12-13T00:06:26.275Z", "deleted": true}]}
        """.utf8))
        let changes = try MiniAppChangeSet(json: json)
        #expect(changes.revision == 9)
        #expect(changes.changes.map(\.id) == ["hallo-orbit", "e2e-test-2"])
        #expect(changes.changes[0].source == "claude-code")
        #expect(changes.changes[0].manifest?["id"] == "hallo-orbit")
        #expect(changes.changes[1].deleted)
        #expect(throws: ExecutorError.self) { try MiniAppChangeSet(json: ["changes": []]) }
    }

    @Test func writesUpdatesAndDeletesSyncedApps() throws {
        var state = ExecutorSyncState()
        let first = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.put("hallo-orbit", revision: 3)]), to: &state)
        #expect(first.written == ["hallo-orbit"])
        #expect(store.manifest(id: "hallo-orbit")?.name == "Hallo")
        #expect(state.revision == 3)
        #expect(state.apps["hallo-orbit"] == .init(source: "t3-code thread x", revision: 3))

        let second = applier.apply(MiniAppChangeSet(revision: 6, changes: [
            Self.put("hallo-orbit", revision: 4, name: "Servus", version: 2),
            Self.put("hallo-orbit", revision: 5, name: "Servus", version: 2),
        ]), to: &state)
        #expect(second.written == ["hallo-orbit"])
        #expect(store.manifest(id: "hallo-orbit")?.name == "Servus")

        let third = applier.apply(MiniAppChangeSet(revision: 7, changes: [Self.delete("hallo-orbit", revision: 7)]), to: &state)
        #expect(third.deleted == ["hallo-orbit"])
        #expect(store.manifest(id: "hallo-orbit") == nil)
        #expect(state.apps.isEmpty)
        #expect(state.revision == 7)
    }

    @Test func neverTouchesBuiltinsOrPhoneOnlyAppsAndRejectsInvalidManifests() throws {
        let builtin = try MiniAppManifest.decode(Data(contentsOf: Fixtures.stepsManifestURL))
        try store.save(builtin)
        let local = try MiniAppManifest.decode(Self.manifest("mein-zaehler").encoded())
        try store.save(local)
        var invalid = Self.manifest("kaputt")
        if case .object(var object) = invalid {
            object["dataBindings"] = ["unknown.key"]
            invalid = .object(object)
        }
        var state = ExecutorSyncState()
        let report = applier.apply(MiniAppChangeSet(revision: 12, changes: [
            Self.put("steps", revision: 8, name: "Fremd", version: 99),
            Self.put("mein-zaehler", revision: 9, name: "Fremd"),
            Self.delete("mein-zaehler", revision: 10),
            .init(id: "kaputt", revision: 11, deleted: false, manifest: invalid),
            .init(id: "anders", revision: 12, deleted: false, manifest: Self.manifest("nicht-anders")),
            Self.delete("nie-gesehen", revision: 12),
        ]), to: &state)
        #expect(report.written.isEmpty)
        #expect(report.deleted.isEmpty)
        #expect(report.skipped.map(\.id) == ["steps", "mein-zaehler", "mein-zaehler", "kaputt", "anders"])
        #expect(report.skipped[0].reason == "eingebaute Mini-App")
        #expect(report.skipped[3].reason.contains("unknown data key"))
        #expect(store.manifest(id: "steps") == builtin)
        #expect(store.manifest(id: "mein-zaehler") == local)
        #expect(store.manifest(id: "kaputt") == nil)
        #expect(state.revision == 12)
        #expect(state.apps.isEmpty)
    }

    @Test func keepsANewerLocalVersionOfASyncedApp() throws {
        var state = ExecutorSyncState(revision: 2, apps: ["wasser": .init(source: "Orbit iOS", revision: 2)])
        try store.save(try MiniAppManifest.decode(Self.manifest("wasser", name: "Lokal", version: 3).encoded()))
        let report = applier.apply(MiniAppChangeSet(revision: 4, changes: [Self.put("wasser", revision: 4, name: "Alt", version: 2)]), to: &state)
        #expect(report.skipped == [.init(id: "wasser", reason: "lokale Version ist neuer")])
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
    }

    @Test func syncerPullsSinceTheSavedRevisionAndPublishes() async throws {
        try stateStore.save(ExecutorSyncState(revision: 2))
        let changes: JSONValue = ["revision": 3, "changes": [[
            "id": "hallo-orbit", "revision": 3, "deleted": false, "source": "claude-code", "manifest": Self.manifest("hallo-orbit"),
        ]]]
        let executor = FakeExecutor([.value(changes), .value(["id": "wasser", "revision": 4])])
        let syncer = MiniAppSyncer(client: executor, applier: applier, stateStore: stateStore,
                                   now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let report = try await syncer.sync { _ in .accept }
        #expect(report.written == ["hallo-orbit"])
        #expect(executor.calls[0].path == "tools.orbit.miniapps.changes")
        #expect(executor.calls[0].input == ["sinceRevision": 2])
        #expect(stateStore.load().revision == 3)
        #expect(stateStore.load().lastSync == Date(timeIntervalSince1970: 1_800_000_000))

        let wasser = try MiniAppManifest.decode(Self.manifest("wasser").encoded())
        try await syncer.publish(wasser) { _ in .accept }
        #expect(executor.calls[1].path == "tools.orbit.miniapps.put")
        #expect(executor.calls[1].input["source"] == "Orbit iOS")
        #expect(executor.calls[1].input["manifest"]?["id"] == "wasser")
        #expect(stateStore.load().apps["wasser"] == .init(source: "Orbit iOS", revision: 4))
        #expect(stateStore.load().revision == 3)
    }
}

struct T3TaskTests {
    let steps = try! MiniAppManifest.decode(Data(contentsOf: Fixtures.stepsManifestURL))

    @Test func buildsTheLaunchRequestForTheOrbitProject() throws {
        let requestID = UUID(uuidString: "2B9C7A43-1F7B-4C40-9C7E-58F4B6E2B0D1")!
        let input = T3TaskRequest.launchInput(instruction: "Zeig zusätzlich die Wochensumme", miniApp: steps, clientRequestID: requestID)
        #expect(input["accountId"] == "acc_29545390-78df-45dc-bfc2-1e0b27b014a1")
        let launch = try #require(input["input"])
        #expect(launch["projectId"] == "mcp:91a8cba3-f1cb-4f49-9b8b-951fa6d175e8")
        #expect(launch["title"] == "Orbit: Schritte – Zeig zusätzlich die Wochensumme")
        #expect(launch["workspaceStrategy"] == ["type": "worktree", "baseRef": "origin/main", "startFromOrigin": true])
        #expect(launch["clientRequestId"] == "2b9c7a43-1f7b-4c40-9c7e-58f4b6e2b0d1")
        let message = try #require(launch["message"]?.string)
        #expect(message.contains("Zeig zusätzlich die Wochensumme"))
        #expect(message.contains("id `steps`"))
        #expect(message.contains("tools.orbit.miniapps.put"))
        #expect(message.contains(#"skills({ app: "orbit", name: "miniapps" })"#))
        #expect(message.contains("PR in hrudek/orbit"))
    }

    @Test func titlesAreShortAndANewTaskHasNoManifest() {
        let long = String(repeating: "Wasser ", count: 20) + "\nzweite Zeile"
        let title = T3TaskRequest.title(instruction: long, miniApp: nil)
        #expect(title.hasPrefix("Orbit: Wasser"))
        #expect(title.hasSuffix("…"))
        #expect(title.count == "Orbit: ".count + 60)
        #expect(!T3TaskRequest.prompt(instruction: "Wasserzähler", miniApp: nil).contains("```json"))
    }

    @Test func readsTheLaunchedThreadAndItsStatus() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let launched: JSONValue = ["content": [], "structuredContent": [
            "threadId": "th-1", "link": "https://t3.example/t/th-1", "projectId": "mcp:x", "runId": "r", "status": "queued",
        ]]
        let task = try T3TaskRequest.task(fromLaunch: launched, title: "Orbit: Wasser", miniAppID: nil, now: now)
        #expect(task == T3Task(threadID: "th-1", title: "Orbit: Wasser", link: URL(string: "https://t3.example/t/th-1"),
                               status: "queued", createdAt: now))
        #expect(task.isActive)
        #expect(task.statusTitle == "Startet")

        #expect(T3TaskRequest.readInput(threadID: "th-1") == ["accountId": "acc_29545390-78df-45dc-bfc2-1e0b27b014a1",
                                                               "input": ["threadId": "th-1", "limit": 1]])
        let read: JSONValue = ["structuredContent": ["thread": ["threadId": "th-1", "title": "Wasserzähler", "status": "completed"], "items": []]]
        let done = try T3TaskRequest.update(task, fromRead: read)
        #expect(done.status == "completed")
        #expect(done.title == "Wasserzähler")
        #expect(!done.isActive)
        #expect(done.statusTitle == "Fertig")
    }

    @Test func keepsTheNewestTasks() {
        let suite = "orbit-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = T3TaskStore(defaults: defaults)
        let tasks = (0..<25).map { T3Task(threadID: "t\($0)", title: "T", status: "running", createdAt: .now) }
        store.save(tasks)
        #expect(store.load().map(\.threadID) == tasks.prefix(20).map(\.threadID))
    }
}
