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

    func local(_ id: String, name: String = "Hallo", version: Int = 1) throws -> MiniAppManifest {
        try MiniAppManifest.decode(Self.manifest(id, name: name, version: version).encoded())
    }

    @Test func writesUpdatesAndDeletesSyncedApps() throws {
        var state = ExecutorSyncState()
        let first = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.put("hallo-orbit", revision: 3)]), to: &state)
        #expect(first.written == ["hallo-orbit"])
        #expect(store.manifest(id: "hallo-orbit")?.name == "Hallo")
        #expect(state.revision == 3)
        #expect(state.apps["hallo-orbit"]?.source == "t3-code thread x")
        #expect(state.apps["hallo-orbit"]?.fingerprint == MiniAppFingerprint.of(try local("hallo-orbit")))

        let second = applier.apply(MiniAppChangeSet(revision: 6, changes: [
            Self.put("hallo-orbit", revision: 4, name: "Servus", version: 2),
            Self.put("hallo-orbit", revision: 5, name: "Servus", version: 2),
        ]), to: &state)
        #expect(second.written == ["hallo-orbit"])
        #expect(store.manifest(id: "hallo-orbit")?.name == "Servus")
        #expect(state.apps["hallo-orbit"]?.revision == 5)

        let third = applier.apply(MiniAppChangeSet(revision: 7, changes: [Self.delete("hallo-orbit", revision: 7)]), to: &state)
        #expect(third.deleted == ["hallo-orbit"])
        #expect(store.manifest(id: "hallo-orbit") == nil)
        #expect(state.apps.isEmpty)
        #expect(state.revision == 7)
    }

    @Test func neverTouchesBuiltinsOrPhoneOnlyAppsAndRejectsInvalidManifests() throws {
        let builtin = try MiniAppManifest.decode(Data(contentsOf: Fixtures.stepsManifestURL))
        try store.save(builtin)
        let phoneOnly = try local("mein-zaehler")
        try store.save(phoneOnly)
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
        #expect(store.manifest(id: "mein-zaehler") == phoneOnly)
        #expect(store.manifest(id: "kaputt") == nil)
        #expect(state.revision == 12)
        #expect(state.apps.isEmpty)
    }

    /// Synced at revision 3, then edited on the phone without publishing.
    func editedOnPhone() throws -> ExecutorSyncState {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.put("wasser", revision: 3)]), to: &state)
        try store.save(try local("wasser", name: "Lokal", version: 2))
        return state
    }

    @Test func aRemoteDeleteKeepsAnUnpublishedPhoneEdit() throws {
        var state = try editedOnPhone()
        let report = applier.apply(MiniAppChangeSet(revision: 4, changes: [Self.delete("wasser", revision: 4)]), to: &state)
        #expect(report.deleted.isEmpty)
        #expect(report.conflicts.map(\.id) == ["wasser"])
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
        #expect(state.apps["wasser"]?.conflict == .init(revision: 4, source: nil, manifest: nil))
        #expect(state.conflicts == ["wasser"])
        #expect(state.revision == 4)
    }

    @Test func aRemotePutWithTheSameVersionKeepsAnUnpublishedPhoneEdit() throws {
        var state = try editedOnPhone()
        let report = applier.apply(MiniAppChangeSet(revision: 5, changes: [Self.put("wasser", revision: 5, name: "Fremd", version: 2)]),
                                   to: &state)
        #expect(report.written.isEmpty)
        #expect(report.conflicts == [.init(id: "wasser", reason: "auf beiden Seiten geändert")])
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
        #expect(state.apps["wasser"]?.conflict?.manifest?["name"] == "Fremd")

        let same = applier.apply(MiniAppChangeSet(revision: 6, changes: [Self.put("wasser", revision: 6, name: "Lokal", version: 2)]),
                                 to: &state)
        #expect(same.conflicts.isEmpty)
        #expect(state.apps["wasser"]?.conflict == nil)
        #expect(state.apps["wasser"]?.revision == 6)
    }

    @Test func aFailedWriteKeepsTheCursorAndIsRetried() throws {
        // A file where the mini-app folder belongs makes every save fail.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: store.directory)
        var state = ExecutorSyncState(revision: 2)
        let failed = applier.apply(MiniAppChangeSet(revision: 5, changes: [
            Self.put("a", revision: 3), Self.put("b", revision: 4), Self.put("c", revision: 5),
        ]), to: &state)
        #expect(failed.failed.map(\.id) == ["a", "b", "c"])
        #expect(state.revision == 2)
        #expect(state.apps.isEmpty)

        try FileManager.default.removeItem(at: store.directory)
        let retried = applier.apply(MiniAppChangeSet(revision: 5, changes: [
            Self.put("a", revision: 3), Self.put("b", revision: 4), Self.put("c", revision: 5),
        ]), to: &state)
        #expect(retried.written == ["a", "b", "c"])
        #expect(state.revision == 5)
    }

    func syncer(_ executor: FakeExecutor) -> MiniAppSyncer {
        MiniAppSyncer(client: executor, applier: applier, stateStore: stateStore, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    }

    static func changes(_ revision: Int, _ changes: [JSONValue] = []) -> ExecutorToolResult {
        .value(["revision": .int(revision), "changes": .array(changes)])
    }

    @Test func pullsSinceTheSavedRevisionThenPublishesPhoneEdits() async throws {
        try stateStore.save(ExecutorSyncState(revision: 2))
        let executor = FakeExecutor([
            Self.changes(3, [["id": "hallo-orbit", "revision": 3, "deleted": false, "source": "claude-code", "manifest": Self.manifest("hallo-orbit")]]),
            Self.changes(3),
            .value(["id": "wasser", "revision": 4, "changed": true]),
        ])
        let syncer = syncer(executor)
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.written == ["hallo-orbit"])
        #expect(executor.calls[0].path == "tools.orbit.miniapps.changes")
        #expect(executor.calls[0].input == ["sinceRevision": 2])
        #expect(stateStore.load().revision == 3)
        #expect(stateStore.load().lastSync == Date(timeIntervalSince1970: 1_800_000_000))

        try store.save(try local("wasser"))
        try await syncer.recordSave(id: "wasser", publish: true)
        let second = try await syncer.sync(push: true) { _ in .accept }
        #expect(second.published == ["wasser"])
        #expect(executor.calls.map(\.path) == ["tools.orbit.miniapps.changes", "tools.orbit.miniapps.changes", "tools.orbit.miniapps.put"])
        #expect(executor.calls[2].input["source"] == "Orbit iOS")
        #expect(executor.calls[2].input["manifest"]?["id"] == "wasser")
        #expect(stateStore.load().apps["wasser"] == .init(source: "Orbit iOS", revision: 4, fingerprint: MiniAppFingerprint.of(try local("wasser"))))
        #expect(stateStore.load().revision == 3)
    }

    @Test func aPushNeverReplacesANewerExecutorVersion() async throws {
        try stateStore.save(try editedOnPhone())
        let executor = FakeExecutor([Self.changes(7, [["id": "wasser", "revision": 7, "deleted": false, "manifest": Self.manifest("wasser", name: "Agent", version: 2)]])])
        let syncer = syncer(executor)
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.conflicts.map(\.id) == ["wasser"])
        #expect(report.published.isEmpty)
        #expect(executor.calls.count == 1)
        #expect(store.manifest(id: "wasser")?.name == "Lokal")

        #expect(try await syncer.resolve(id: "wasser", keepPhone: false))
        #expect(store.manifest(id: "wasser")?.name == "Agent")
        #expect(stateStore.load().apps["wasser"]?.conflict == nil)
        #expect(stateStore.load().apps["wasser"]?.revision == 7)
    }

    @Test func keepingThePhoneVersionPublishesIt() async throws {
        try stateStore.save(try editedOnPhone())
        let executor = FakeExecutor([
            Self.changes(7, [["id": "wasser", "revision": 7, "deleted": false, "manifest": Self.manifest("wasser", name: "Agent", version: 2)]]),
            Self.changes(7),
            .value(["id": "wasser", "revision": 8]),
        ])
        let syncer = syncer(executor)
        _ = try await syncer.sync(push: true) { _ in .accept }
        #expect(try await syncer.resolve(id: "wasser", keepPhone: true) == false)
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.published == ["wasser"])
        #expect(executor.calls[2].input["manifest"]?["name"] == "Lokal")
        #expect(stateStore.load().apps["wasser"]?.revision == 8)
    }

    @Test func aPhoneDeletionIsPushedAndNotResurrected() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.put("wasser", revision: 3)]), to: &state)
        try stateStore.save(state)
        try store.delete(id: "wasser")
        let executor = FakeExecutor([
            Self.changes(4, [["id": "wasser", "revision": 4, "deleted": false, "manifest": Self.manifest("wasser", name: "Agent", version: 2)]]),
            Self.changes(4),
            .value(["deleted": true, "revision": 5]),
        ])
        let syncer = syncer(executor)
        try await syncer.recordDelete(id: "wasser")
        #expect(stateStore.load().apps["wasser"]?.deletedOnPhone == true)

        let first = try await syncer.sync(push: false) { _ in .accept }
        #expect(first.conflicts == [.init(id: "wasser", reason: "auf dem iPhone gelöscht, in Executor geändert")])
        #expect(store.manifest(id: "wasser") == nil)

        _ = try await syncer.resolve(id: "wasser", keepPhone: true)
        _ = try await syncer.sync(push: true) { _ in .accept }
        #expect(executor.calls.last?.path == "tools.orbit.miniapps.delete")
        #expect(executor.calls.last?.input == ["id": "wasser"])
        #expect(stateStore.load().apps["wasser"] == nil)
        #expect(store.manifest(id: "wasser") == nil)
    }

    @Test func aNeverPublishedAppIsForgottenWhenDeleted() async throws {
        let syncer = syncer(FakeExecutor([]))
        try await syncer.recordSave(id: "neu", publish: true)
        #expect(stateStore.load().apps["neu"] == .init(revision: 0))
        try await syncer.recordDelete(id: "neu")
        #expect(stateStore.load().apps.isEmpty)
        try await syncer.recordSave(id: "privat", publish: false)
        #expect(stateStore.load().apps.isEmpty)
    }

    @Test func syncAndLocalChangesDoNotOverwriteEachOther() async throws {
        let executor = FakeExecutor([Self.changes(3, [["id": "hallo-orbit", "revision": 3, "deleted": false, "manifest": Self.manifest("hallo-orbit")]])])
        executor.delay = .milliseconds(100)
        let syncer = syncer(executor)
        async let pulled = syncer.sync(push: false) { _ in .accept }
        try await Task.sleep(for: .milliseconds(10))
        try await syncer.recordSave(id: "neu", publish: true)
        _ = try await pulled
        let state = stateStore.load()
        #expect(state.revision == 3)
        #expect(Set(state.apps.keys) == ["hallo-orbit", "neu"])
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
        let task = try T3TaskRequest.task(fromLaunch: launched, title: "Orbit: Wasser", now: now)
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
