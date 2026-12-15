import Foundation
import Testing

struct MiniAppSyncTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "orbit-sync-\(UUID().uuidString)", directoryHint: .isDirectory)
    var store: MiniAppStore { MiniAppStore(directory: directory.appending(path: "MiniApps", directoryHint: .isDirectory)) }
    var stateStore: ExecutorSyncStateStore { ExecutorSyncStateStore(url: directory.appending(path: "executor-sync.json")) }
    var applier: MiniAppSyncApplier { MiniAppSyncApplier(store: store) }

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
          {"id": "e2e-test-2", "revision": 5, "updatedAt": "2026-12-13T00:06:26.275Z", "deleted": true}], "hasMore": true}
        """.utf8))
        let changes = try MiniAppChangeSet(json: json)
        #expect(changes.revision == 9)
        #expect(changes.hasMore)
        #expect(try MiniAppChangeSet(json: ["revision": 1, "changes": []]).hasMore == false)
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

    @Test func neverTouchesPhoneOnlyAppsAndRejectsInvalidManifests() throws {
        let phoneOnly = try local("mein-zaehler")
        try store.save(phoneOnly)
        var invalid = Self.manifest("kaputt")
        if case .object(var object) = invalid {
            object["dataBindings"] = ["unknown.key"]
            invalid = .object(object)
        }
        var state = ExecutorSyncState()
        let report = applier.apply(MiniAppChangeSet(revision: 12, changes: [
            Self.put("mein-zaehler", revision: 9, name: "Fremd"),
            Self.delete("mein-zaehler", revision: 10),
            .init(id: "kaputt", revision: 11, deleted: false, manifest: invalid),
            .init(id: "anders", revision: 12, deleted: false, manifest: Self.manifest("nicht-anders")),
            Self.delete("nie-gesehen", revision: 12),
        ]), to: &state)
        #expect(report.written.isEmpty)
        #expect(report.deleted.isEmpty)
        #expect(report.skipped.map(\.id) == ["kaputt", "anders"])
        #expect(report.skipped[0].reason.contains("unknown data key"))
        #expect(report.conflicts.map(\.id) == ["mein-zaehler", "mein-zaehler"])
        #expect(store.manifest(id: "mein-zaehler") == phoneOnly)
        #expect(store.manifest(id: "kaputt") == nil)
        #expect(state.revision == 12)
        #expect(state.apps.keys.sorted() == ["mein-zaehler"])
        #expect(state.apps["mein-zaehler"]?.conflict == .init(revision: 10, manifest: nil))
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
        #expect(state.apps["wasser"]?.conflictKind == .deletedInExecutor)
        #expect(state.conflicts == ["wasser"])
        #expect(state.revision == 4)
    }

    @Test func aRemotePutWithTheSameVersionKeepsAnUnpublishedPhoneEdit() throws {
        var state = try editedOnPhone()
        let report = applier.apply(MiniAppChangeSet(revision: 5, changes: [Self.put("wasser", revision: 5, name: "Fremd", version: 2)]),
                                   to: &state)
        #expect(report.written.isEmpty)
        #expect(report.conflicts == [.init(id: "wasser", reason: "changed on both sides")])
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
        #expect(state.apps["wasser"]?.conflict?.manifest?["name"] == "Fremd")
        #expect(state.apps["wasser"]?.conflictKind == .changedInBoth)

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

        try await syncer.save(try local("wasser"), base: nil, publish: true).value
        let second = try await syncer.sync(push: true) { _ in .accept }
        #expect(second.published == ["wasser"])
        #expect(executor.calls.map(\.path) == ["tools.orbit.miniapps.changes", "tools.orbit.miniapps.changes", "tools.orbit.miniapps.put"])
        #expect(executor.calls[2].input["source"] == "Orbit iOS")
        #expect(executor.calls[2].input["manifest"]?["id"] == "wasser")
        #expect(executor.calls[2].input["baseRevision"] == 0)
        #expect(stateStore.load().apps["wasser"] == .init(source: "Orbit iOS", revision: 4, fingerprint: MiniAppFingerprint.of(try local("wasser"))))
        #expect(stateStore.load().revision == 3)
    }

    /// An old build skipped Executor's `steps` (revision 18) as built-in, so its cursor is already past it.
    @Test func anUpdateRefetchesTheStepsAnOldBuildSkipped() async throws {
        try store.save(LegacyBuiltins.steps)
        try stateStore.save(ExecutorSyncState(revision: 19))
        LegacyBuiltins.migrate(store: store, syncState: stateStore)
        #expect(store.manifest(id: "steps") == nil)
        #expect(stateStore.load().revision == 0)

        let executor = FakeExecutor([
            Self.changes(19, [["id": "steps", "revision": 18, "deleted": false, "manifest": Self.manifest("steps", name: "Steps")]]),
        ])
        _ = try await syncer(executor).sync(push: false) { _ in .accept }
        #expect(executor.calls[0].input == ["sinceRevision": 0])
        #expect(store.manifest(id: "steps")?.name == "Steps")

        LegacyBuiltins.migrate(store: store, syncState: stateStore)
        #expect(stateStore.load().revision == 19)
    }

    @Test func anEditedFormerBuiltinMeetsExecutorsStepsAsAConflict() async throws {
        var edited = LegacyBuiltins.steps
        edited.version = 2
        try store.save(edited)
        try stateStore.save(ExecutorSyncState(revision: 19))
        LegacyBuiltins.migrate(store: store, syncState: stateStore)
        #expect(store.manifest(id: "steps") == edited)
        #expect(stateStore.load().revision == 0)

        let executor = FakeExecutor([
            Self.changes(19, [["id": "steps", "revision": 18, "deleted": false, "manifest": Self.manifest("steps", name: "Steps")]]),
        ])
        let report = try await syncer(executor).sync(push: false) { _ in .accept }
        #expect(report.conflicts.map(\.id) == ["steps"])
        #expect(store.manifest(id: "steps") == edited)

        LegacyBuiltins.migrate(store: store, syncState: stateStore)
        #expect(stateStore.load().revision == 19)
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
        #expect(executor.calls[2].input["baseRevision"] == 7)
        #expect(stateStore.load().apps["wasser"]?.revision == 8)
    }

    @Test func aPhoneDeletionIsPushedAndNotResurrected() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.put("wasser", revision: 3)]), to: &state)
        try stateStore.save(state)
        let executor = FakeExecutor([
            Self.changes(4, [["id": "wasser", "revision": 4, "deleted": false, "manifest": Self.manifest("wasser", name: "Agent", version: 2)]]),
            Self.changes(4),
            .value(["deleted": true, "revision": 5]),
        ])
        let syncer = syncer(executor)
        try await syncer.delete(id: "wasser")
        #expect(store.manifest(id: "wasser") == nil)
        #expect(stateStore.load().apps["wasser"]?.deletedOnPhone == true)

        let first = try await syncer.sync(push: false) { _ in .accept }
        #expect(first.conflicts == [.init(id: "wasser", reason: "deleted on this iPhone, changed in Executor")])
        #expect(stateStore.load().apps["wasser"]?.conflictKind == .deletedOnIPhone)
        #expect(store.manifest(id: "wasser") == nil)

        _ = try await syncer.resolve(id: "wasser", keepPhone: true)
        _ = try await syncer.sync(push: true) { _ in .accept }
        #expect(executor.calls.last?.path == "tools.orbit.miniapps.delete")
        #expect(executor.calls.last?.input == ["id": "wasser"])
        #expect(stateStore.load().apps["wasser"] == .init(revision: 5))
        #expect(store.manifest(id: "wasser") == nil)
    }

    @Test func aNeverPublishedAppIsForgottenWhenDeleted() async throws {
        let syncer = syncer(FakeExecutor([]))
        try await syncer.save(try local("neu"), base: nil, publish: true).value
        #expect(stateStore.load().apps["neu"] == .init(revision: 0))
        try await syncer.delete(id: "neu")
        #expect(stateStore.load().apps.isEmpty)
        try await syncer.save(try local("privat"), base: nil, publish: false).value
        #expect(stateStore.load().apps.isEmpty)
        #expect(store.manifest(id: "privat") != nil)
    }

    @Test func aSaveDoesNotWaitForASyncPausedOnApproval() async throws {
        let pulling = Gate(), approved = Gate()
        let executor = FakeExecutor([Self.changes(3, [Self.putJSON("hallo-orbit", revision: 3)])])
        executor.beforeCall = {
            await pulling.open()
            await approved.wait()
        }
        let syncer = syncer(executor)
        let pulled = Task { try await syncer.sync(push: false) { _ in .accept } }
        await pulling.wait()
        let recorded = try syncer.save(try local("neu"), base: nil, publish: true)
        #expect(store.manifest(id: "neu") != nil)
        await approved.open()
        _ = try await pulled.value
        try await recorded.value
        let state = stateStore.load()
        #expect(state.revision == 3)
        #expect(Set(state.apps.keys) == ["hallo-orbit", "neu"])
    }

    @Test func aNewMiniAppSavedWhileAPullBringsTheSameIDBecomesAConflict() async throws {
        let pulling = Gate(), approved = Gate()
        let executor = FakeExecutor([Self.changes(3, [Self.putJSON("x", revision: 3, name: "Agent")]), Self.changes(3)])
        executor.beforeCall = {
            await pulling.open()
            await approved.wait()
        }
        let syncer = syncer(executor)
        let pulled = Task { try await syncer.sync(push: false) { _ in .accept } }
        await pulling.wait()
        let recorded = try syncer.save(try local("x", name: "Mine"), base: nil, publish: true)
        await approved.open()
        let report = try await pulled.value
        try await recorded.value
        #expect(report.conflicts.map(\.id) == ["x"])
        #expect(stateStore.load().apps["x"]?.conflict?.manifest?["name"] == "Agent")

        let next = try await syncer.sync(push: true) { _ in .accept }
        #expect(next.failed.isEmpty && next.published.isEmpty)
        #expect(!executor.calls.contains { $0.path == "tools.orbit.miniapps.put" })
        #expect(try await syncer.resolve(id: "x", keepPhone: false))
        #expect(store.manifest(id: "x")?.name == "Agent")
    }

    @Test func aDeleteSomeoneElseDidFirstForgetsTheMiniApp() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("w", revision: 2)]), to: &state)
        try stateStore.save(state)
        let executor = FakeExecutor([
            Self.changes(2), .value(["deleted": false, "revision": 4]),
            Self.changes(4, [["id": "w", "revision": 3, "deleted": true], Self.putJSON("o", revision: 4)]),
            .value(["id": "w", "revision": 5, "changed": true]),
        ])
        let syncer = syncer(executor)
        try await syncer.delete(id: "w")
        _ = try await syncer.sync(push: true) { _ in .accept }
        #expect(stateStore.load().apps["w"] == nil)

        try await syncer.save(try local("w", name: "Neu"), base: nil, publish: true).value
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.published == ["w"])
        #expect(executor.calls.last?.input["baseRevision"] == 0)
    }

    @Test func aRejectedPutThePullDoesNotExplainReadsExecutorsVersion() async throws {
        var state = ExecutorSyncState(revision: 9)
        state.apps["wasser"] = .init(revision: 8)
        try stateStore.save(state)
        try store.save(try local("wasser", name: "Lokal"))
        let executor = FakeExecutor([
            Self.changes(9), Self.changes(9),
            .value(["id": "wasser", "revision": 6, "source": "claude", "manifest": Self.manifest("wasser", name: "Agent", version: 2)]),
        ])
        executor.failures["tools.orbit.miniapps.put"] = .toolFailed(#"MINIAPP_CONFLICT: "wasser" is at revision 6, not baseRevision 8."#)
        let syncer = syncer(executor)
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(executor.calls.last?.path == "tools.orbit.miniapps.get")
        #expect(report.conflicts.map(\.id) == ["wasser"])
        #expect(report.failed.isEmpty)
        #expect(stateStore.load().apps["wasser"]?.conflict == .init(revision: 6, source: "claude", manifest: Self.manifest("wasser", name: "Agent", version: 2)))

        _ = try await syncer.resolve(id: "wasser", keepPhone: true)
        #expect(stateStore.load().apps["wasser"]?.revision == 6)
    }

    @Test func aMiniAppRecreatedAfterItsDeletionWasPushedIsNoConflict() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("wasser", revision: 2)]), to: &state)
        try stateStore.save(state)
        let executor = FakeExecutor([
            Self.changes(2), .value(["deleted": true, "revision": 3]),
            Self.changes(3, [["id": "wasser", "revision": 3, "deleted": true]]), .value(["id": "wasser", "revision": 4, "changed": true]),
            Self.changes(4, [Self.putJSON("wasser", revision: 4, name: "Neu")]),
        ])
        let syncer = syncer(executor)
        try await syncer.delete(id: "wasser")
        _ = try await syncer.sync(push: true) { _ in .accept }
        try await syncer.save(try local("wasser", name: "Neu"), base: nil, publish: true).value

        let pushed = try await syncer.sync(push: true) { _ in .accept }
        #expect(pushed.conflicts.isEmpty)
        #expect(pushed.published == ["wasser"])
        #expect(executor.calls[3].input["baseRevision"] == 3)
        let echoed = try await syncer.sync(push: true) { _ in .accept }
        #expect(echoed.published.isEmpty && echoed.conflicts.isEmpty && echoed.written.isEmpty)
        #expect(store.manifest(id: "wasser")?.name == "Neu")
        #expect(stateStore.load().apps["wasser"]?.revision == 4)
    }

    static func putJSON(_ id: String, revision: Int, name: String = "Hallo", version: Int = 1) -> JSONValue {
        ["id": .string(id), "revision": .int(revision), "deleted": false, "source": "t3", "manifest": manifest(id, name: name, version: version)]
    }

    /// A folder at `<id>.json` makes writing that mini-app fail.
    func blockWrites(_ id: String) throws {
        let folder = store.directory.appending(path: "\(id).json", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appending(path: "x"))
    }

    @Test func replayingABatchAfterACrashChangesNothing() throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.put("a", revision: 2), Self.put("b", revision: 3)]), to: &state)
        try stateStore.save(state)
        let batch = MiniAppChangeSet(revision: 6, changes: [Self.put("a", revision: 4, name: "Neu", version: 2),
                                                            Self.delete("b", revision: 5), Self.put("c", revision: 6)])
        var applied = stateStore.load()
        _ = applier.apply(batch, to: &applied)
        // The app stops before the state is saved; the next sync gets the same batch again.
        var replay = stateStore.load()
        let report = applier.apply(batch, to: &replay)
        #expect(report.conflicts.isEmpty && report.skipped.isEmpty && report.failed.isEmpty)
        #expect(store.manifest(id: "a")?.name == "Neu")
        #expect(store.manifest(id: "b") == nil)
        #expect(replay.apps["a"]?.revision == 4)
        #expect(replay.apps["c"]?.fingerprint != nil)
        #expect(replay.revision == 6)
    }

    @Test func theCursorStopsBeforeTheFirstFailureInAMixedBatch() throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("d", revision: 2)]), to: &state)
        try blockWrites("b")
        let batch = MiniAppChangeSet(revision: 6, changes: [Self.put("a", revision: 3), Self.put("b", revision: 4),
                                                            Self.put("c", revision: 5), Self.delete("d", revision: 6)])
        let report = applier.apply(batch, to: &state)
        #expect(report.failed.map(\.id) == ["b"])
        #expect(state.revision == 3)
        #expect(state.apps["b"] == nil)

        try FileManager.default.removeItem(at: store.directory.appending(path: "b.json"))
        let again = applier.apply(MiniAppChangeSet(revision: 6, changes: batch.changes.filter { $0.revision > state.revision }), to: &state)
        #expect(again.written == ["b"])
        #expect(again.conflicts.isEmpty && again.failed.isEmpty)
        #expect(state.revision == 6)
        #expect(Set(state.apps.keys) == ["a", "b", "c"])
        #expect(store.manifest(id: "d") == nil)
    }

    @Test func aFailedLocalDeleteIsRetried() throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("a", revision: 2)]), to: &state)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: store.directory.path)
        let report = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.delete("a", revision: 3)]), to: &state)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.directory.path)
        #expect(report.failed.map(\.id) == ["a"])
        #expect(state.revision == 2)
        #expect(state.apps["a"] != nil)
        let again = applier.apply(MiniAppChangeSet(revision: 3, changes: [Self.delete("a", revision: 3)]), to: &state)
        #expect(again.deleted == ["a"])
        #expect(state.revision == 3)
    }

    @Test func aFailedRemoteDeleteKeepsTheTombstone() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("a", revision: 2)]), to: &state)
        try stateStore.save(state)
        let executor = FakeExecutor([Self.changes(2)])
        executor.failures["tools.orbit.miniapps.delete"] = .server(500)
        let syncer = syncer(executor)
        try await syncer.delete(id: "a")
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.failed.map(\.id) == ["a"])
        #expect(stateStore.load().apps["a"]?.deletedOnPhone == true)

        let later = FakeExecutor([Self.changes(3, [Self.putJSON("a", revision: 3, name: "Agent", version: 2)])])
        let next = try await self.syncer(later).sync(push: true) { _ in .accept }
        #expect(next.conflicts.map(\.id) == ["a"])
        #expect(store.manifest(id: "a") == nil)
        #expect(later.calls.count == 1)
    }

    @Test func oneFailingPushDoesNotHoldBackTheOthers() async throws {
        let executor = FakeExecutor([Self.changes(0), .value(["revision": 1]), Self.changes(1), .value(["revision": 2])])
        executor.failures["tools.orbit.miniapps.delete"] = .server(500)
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 0, changes: [Self.put("alt", revision: 1)]), to: &state)
        try stateStore.save(state)
        let syncer = syncer(executor)
        try await syncer.delete(id: "alt")
        try await syncer.save(try local("b"), base: nil, publish: true).value
        let first = try await syncer.sync(push: true) { _ in .accept }
        #expect(first.failed.map(\.id) == ["alt"])
        #expect(first.published == ["b"])

        try await syncer.save(try local("c"), base: nil, publish: true).value
        let second = try await syncer.sync(push: true) { _ in .accept }
        #expect(second.failed.map(\.id) == ["alt"])
        #expect(second.published == ["c"])
    }

    @Test func twoSyncsAtOncePushOnce() async throws {
        let executor = FakeExecutor([Self.changes(0), .value(["revision": 1]), Self.changes(1, [Self.putJSON("w", revision: 1)])])
        let syncer = syncer(executor)
        try await syncer.save(try local("w"), base: nil, publish: true).value
        async let one = syncer.sync(push: true) { _ in .accept }
        async let two = syncer.sync(push: true) { _ in .accept }
        let (first, second) = try await (one, two)
        #expect(first.published.count + second.published.count == 1)
        #expect(executor.calls.filter { $0.path == "tools.orbit.miniapps.put" }.count == 1)
        #expect(stateStore.load().apps["w"]?.conflict == nil)
        #expect(stateStore.load().revision == 1)
    }

    @Test func keepingThePhoneVersionAfterARemoteDeletePutsItBack() async throws {
        try stateStore.save(try editedOnPhone())
        let executor = FakeExecutor([Self.changes(4, [["id": "wasser", "revision": 4, "deleted": true]]), Self.changes(4), .value(["revision": 5])])
        let syncer = syncer(executor)
        _ = try await syncer.sync(push: true) { _ in .accept }
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
        _ = try await syncer.resolve(id: "wasser", keepPhone: true)
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.published == ["wasser"])
        #expect(executor.calls.last?.input["baseRevision"] == 4)
        #expect(stateStore.load().apps["wasser"]?.revision == 5)
    }

    @Test func aFailedPushKeepsWhatThePullApplied() async throws {
        let executor = FakeExecutor([Self.changes(3, [Self.putJSON("vom-agent", revision: 3)]),
                                     .approvalRequired(.init(requestID: "r", message: "m")), .approvalRequired(.init(requestID: "r", message: "m"))])
        let syncer = syncer(executor)
        try await syncer.save(try local("mine"), base: nil, publish: true).value
        let report = try await syncer.sync(push: true) { _ in .decline }
        #expect(report.written == ["vom-agent"])
        #expect(report.changedApps)
        #expect(report.failed == [.init(id: "mine", reason: "The approval was declined.")])
        #expect(stateStore.load().apps["mine"] == .init(revision: 0))
    }

    @Test func anUnauthorizedPushStopsAndAsksForSignIn() async throws {
        let executor = FakeExecutor([Self.changes(0)])
        executor.failures["tools.orbit.miniapps.put"] = .unauthorized
        let syncer = syncer(executor)
        try await syncer.save(try local("a"), base: nil, publish: true).value
        try await syncer.save(try local("b"), base: nil, publish: true).value
        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.signInRequired)
        #expect(report.failed.map(\.id) == ["a"])
        #expect(executor.calls.filter { $0.path == "tools.orbit.miniapps.put" }.count == 1)
    }

    @MainActor @Test func theServiceReloadsAfterAPullEvenWhenThePushFails() async throws {
        let executor = FakeExecutor([Self.changes(3, [Self.putJSON("vom-agent", revision: 3)])])
        executor.failures["tools.orbit.miniapps.put"] = .server(500)
        let service = ExecutorService(store: FakeCredentialStore(.personalToken("t")), client: executor, applier: applier,
                                      stateStore: stateStore, defaults: UserDefaults(suiteName: "sync-\(UUID())")!, clientVersion: "1")
        var reloads = 0
        service.miniAppsChanged = { reloads += 1 }
        try await syncer(FakeExecutor([])).save(try local("mine"), base: nil, publish: true).value
        await service.sync()
        #expect(store.manifest(id: "vom-agent") != nil)
        #expect(reloads == 1)
        #expect(service.lastError?.contains("mine") == true)
        #expect(service.lastReport?.written == ["vom-agent"])
    }

    @Test func aMiniAppRecreatedAfterAnUnpushedDeleteIsNewAgain() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("wasser", revision: 2)]), to: &state)
        try stateStore.save(state)
        let offline = syncer(FakeExecutor([]))
        try await offline.delete(id: "wasser")
        try await offline.save(try local("wasser", name: "Ganz neu"), base: nil, publish: true).value
        #expect(stateStore.load().apps["wasser"] == .init(source: "t3-code thread x", revision: 2, fingerprint: nil))

        let executor = FakeExecutor([Self.changes(3, [Self.putJSON("wasser", revision: 3, name: "Agent", version: 2)])])
        let report = try await syncer(executor).sync(push: true) { _ in .accept }
        #expect(report.conflicts == [.init(id: "wasser", reason: "changed on both sides")])
        #expect(store.manifest(id: "wasser")?.name == "Ganz neu")

        let pushed = FakeExecutor([Self.changes(3), .value(["revision": 4])])
        _ = try await syncer(pushed).resolve(id: "wasser", keepPhone: true)
        _ = try await syncer(pushed).sync(push: true) { _ in .accept }
        #expect(pushed.calls.last?.path == "tools.orbit.miniapps.put")
        #expect(pushed.calls.last?.input["manifest"]?["name"] == "Ganz neu")
        #expect(pushed.calls.last?.input["baseRevision"] == 3)
    }

    @Test func anEditOfAVersionASyncReplacedBecomesAConflict() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("a", revision: 2, name: "V1")]), to: &state)
        try stateStore.save(state)
        let opened = try #require(store.manifest(id: "a"))
        let executor = FakeExecutor([Self.changes(3, [Self.putJSON("a", revision: 3, name: "Agent", version: 2)]), Self.changes(3)])
        let syncer = syncer(executor)
        _ = try await syncer.sync(push: true) { _ in .accept }
        #expect(store.manifest(id: "a")?.name == "Agent")

        var edited = opened
        edited.name = "V1 + KI"
        edited.version = 2
        try await syncer.save(edited, base: opened, publish: true).value
        let conflict = try #require(stateStore.load().apps["a"]?.conflict)
        #expect(conflict.revision == 3)
        #expect(conflict.manifest?["name"] == "Agent")
        #expect(store.manifest(id: "a")?.name == "V1 + KI")

        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.published.isEmpty)
        #expect(!executor.calls.contains { $0.path == "tools.orbit.miniapps.put" })
        #expect(try await syncer.resolve(id: "a", keepPhone: false))
        #expect(store.manifest(id: "a")?.name == "Agent")
    }

    @Test func aPutExecutorRejectsBecomesAConflict() async throws {
        try stateStore.save(try editedOnPhone())
        let executor = FakeExecutor([Self.changes(3), Self.changes(7, [Self.putJSON("wasser", revision: 7, name: "Agent", version: 2)])])
        executor.failures["tools.orbit.miniapps.put"] = .toolFailed(#"The app threw Error: MINIAPP_CONFLICT: "wasser" is at revision 7, not baseRevision 3."#)
        let report = try await syncer(executor).sync(push: true) { _ in .accept }
        #expect(executor.calls.map(\.path) == ["tools.orbit.miniapps.changes", "tools.orbit.miniapps.put", "tools.orbit.miniapps.changes"])
        #expect(executor.calls[1].input["baseRevision"] == 3)
        #expect(executor.calls[2].input == ["sinceRevision": 3])
        #expect(report.conflicts.map(\.id) == ["wasser"])
        #expect(report.failed.isEmpty && report.published.isEmpty)
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
        #expect(stateStore.load().apps["wasser"]?.conflict?.revision == 7)
    }

    /// A manifest in a `formatVersion` this build does not know yet.
    static func future(_ id: String) -> JSONValue {
        guard case .object(var object) = manifest(id) else { fatalError() }
        object["formatVersion"] = 2
        return .object(object)
    }

    func syncer(_ executor: FakeExecutor, reader: String) -> MiniAppSyncer {
        MiniAppSyncer(client: executor, applier: MiniAppSyncApplier(store: store, reader: reader), stateStore: stateStore)
    }

    @Test func anUnreadableManifestIsFetchedAgainOnceByANewerBuild() async throws {
        let feed: [JSONValue] = [["id": "neu", "revision": 3, "deleted": false, "manifest": Self.future("neu")], Self.putJSON("hallo", revision: 4)]
        let executor = FakeExecutor([Self.changes(5, feed), Self.changes(5)])
        let report = try await syncer(executor, reader: "1/100").sync(push: false) { _ in .accept }
        #expect(report.skipped.map(\.id) == ["neu"])
        #expect(report.written == ["hallo"])
        #expect(stateStore.load().revision == 5)
        #expect(stateStore.load().unreadable == ["neu": 3])

        // The same build does not fetch it again: the feed is not stuck.
        _ = try await syncer(executor, reader: "1/100").sync(push: false) { _ in .accept }
        #expect(executor.calls[1].input == ["sinceRevision": 5])

        // After an update (here the newer build reads the manifest) it is fetched by id; the cursor stays.
        let updated = FakeExecutor([.value(Self.putJSON("neu", revision: 3, name: "Neu")), Self.changes(5), Self.changes(5)])
        let second = try await syncer(updated, reader: "2/101").sync(push: false) { _ in .accept }
        #expect(updated.calls.map(\.path) == ["tools.orbit.miniapps.get", "tools.orbit.miniapps.changes"])
        #expect(updated.calls[0].input == ["id": "neu"])
        #expect(updated.calls[1].input == ["sinceRevision": 5])
        #expect(second.written == ["neu"])
        #expect(store.manifest(id: "neu")?.name == "Neu")
        #expect(stateStore.load().revision == 5)
        #expect(stateStore.load().unreadable == nil)
        _ = try await syncer(updated, reader: "2/101").sync(push: false) { _ in .accept }
        #expect(updated.calls.count == 3)
        #expect(updated.calls[2].input == ["sinceRevision": 5])
    }

    @Test func aRetriedAppThatIsGoneIsDroppedAndOneThatFailsIsKept() async throws {
        try stateStore.save(ExecutorSyncState(revision: 5, unreadable: ["fort": 2, "weg": 3], reader: "1/100"))
        let executor = FakeExecutor([Self.changes(5)])
        executor.failures["tools.orbit.miniapps.get"] = .toolFailed(#"No app with id "weg". miniapps.list shows the stored ids."#)
        _ = try await syncer(executor, reader: "2/101").sync(push: false) { _ in .accept }
        #expect(stateStore.load().unreadable == nil)
        #expect(stateStore.load().reader == "2/101")

        try stateStore.save(ExecutorSyncState(revision: 5, unreadable: ["neu": 3], reader: "1/100"))
        let failing = FakeExecutor([Self.changes(5)])
        failing.failures["tools.orbit.miniapps.get"] = .server(502)
        _ = try await syncer(failing, reader: "2/101").sync(push: false) { _ in .accept }
        #expect(stateStore.load().unreadable == ["neu": 3])
        #expect(stateStore.load().reader == "1/100")
        #expect(stateStore.load().revision == 5)
    }

    @Test func anAppWhoseFetchKeepsFailingIsGivenUpAfterFiveSyncs() async throws {
        let broken = ExecutorError.toolFailed("manifest store corrupt")
        try stateStore.save(ExecutorSyncState(revision: 5, unreadable: ["kaputt": 3], reader: "1/100"))
        for sync in 1..<MiniAppSyncer.maxUnreadableFetches {
            let failing = FakeExecutor([Self.changes(5)])
            failing.failures["tools.orbit.miniapps.get"] = broken
            let report = try await syncer(failing, reader: "2/101").sync(push: false) { _ in .accept }
            #expect(report.skipped.isEmpty)
            #expect(stateStore.load().unreadable == ["kaputt": 3])
            #expect(stateStore.load().unreadableFailures == ["kaputt": sync])
        }
        let failing = FakeExecutor([Self.changes(5)])
        failing.failures["tools.orbit.miniapps.get"] = broken
        let report = try await syncer(failing, reader: "2/101").sync(push: false) { _ in .accept }
        #expect(report.skipped.map(\.id) == ["kaputt"])
        #expect(stateStore.load().unreadable == nil)
        #expect(stateStore.load().unreadableFailures == nil)
        #expect(stateStore.load().reader == "2/101")

        let next = FakeExecutor([Self.changes(5)])
        _ = try await syncer(next, reader: "2/101").sync(push: false) { _ in .accept }
        #expect(next.calls.map(\.path) == ["tools.orbit.miniapps.changes"])
    }

    @Test func syncsWithoutAConnectionNeverGiveUpAnApp() async throws {
        try stateStore.save(ExecutorSyncState(revision: 5, unreadable: ["neu": 3], reader: "1/100"))
        for _ in 0...MiniAppSyncer.maxUnreadableFetches {
            let offline = FakeExecutor([Self.changes(5)])
            offline.failures["tools.orbit.miniapps.get"] = .server(502)
            let report = try await syncer(offline, reader: "2/101").sync(push: false) { _ in .accept }
            #expect(report.skipped.isEmpty)
        }
        #expect(stateStore.load().unreadable == ["neu": 3])
        #expect(stateStore.load().unreadableFailures == nil)
    }

    @Test func pagesThroughTheFeedWhileHasMore() async throws {
        let page = { (revision: Int, hasMore: Bool) -> ExecutorToolResult in
            .value(["revision": .int(revision), "changes": [Self.putJSON("app\(revision)", revision: revision)], "hasMore": .bool(hasMore)])
        }
        let executor = FakeExecutor([page(1, true), page(2, true), page(3, false)])
        let report = try await syncer(executor).sync(push: false) { _ in .accept }
        #expect(executor.calls.map(\.input) == [["sinceRevision": 0], ["sinceRevision": 1], ["sinceRevision": 2]])
        #expect(report.written == ["app1", "app2", "app3"])
        #expect(stateStore.load().revision == 3)
    }

    @Test func aPageThatDoesNotMoveTheCursorEndsTheSync() async throws {
        try blockWrites("app1")
        let executor = FakeExecutor([.value(["revision": 1, "changes": [Self.putJSON("app1", revision: 1)], "hasMore": true])])
        let report = try await syncer(executor).sync(push: false) { _ in .accept }
        #expect(executor.calls.count == 1)
        #expect(report.failed.map(\.id) == ["app1"])
        #expect(stateStore.load().revision == 0)
    }

    /// `executor-sync.json` as builds before #48 wrote it: no `unreadable`, `reader` or `publishAs`.
    @Test func decodesASyncStateWrittenByAnOlderBuild() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("""
        {"apps":{"hallo":{"deletedOnPhone":false,"fingerprint":"8f1c","revision":3,"source":"t3-code thread x"},\
        "lokal":{"deletedOnPhone":false,"revision":0},\
        "wasser":{"conflict":{"manifest":{"id":"wasser"},"revision":7,"source":"claude"},"deletedOnPhone":true,"fingerprint":"aa","revision":4}},\
        "lastSync":"2026-12-10T08:30:00Z","revision":7}
        """.utf8).write(to: stateStore.url)
        let state = stateStore.load()
        #expect(state.revision == 7)
        #expect(state.lastSync == Date(timeIntervalSince1970: 1_796_891_400))
        #expect(state.apps["hallo"] == .init(source: "t3-code thread x", revision: 3, fingerprint: "8f1c"))
        #expect(state.apps["lokal"] == .init(revision: 0))
        #expect(state.apps["wasser"]?.deletedOnPhone == true)
        #expect(state.apps["wasser"]?.conflict == .init(revision: 7, source: "claude", manifest: ["id": "wasser"]))
        #expect(state.unreadable == nil && state.reader == nil && state.unreadableFailures == nil)
    }

    @Test func aLaterChangeSettlesAnUnreadableManifest() throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 3, changes: [
            .init(id: "a", revision: 2, deleted: false, manifest: Self.future("a")),
            .init(id: "b", revision: 3, deleted: false, manifest: Self.future("b")),
        ]), to: &state)
        #expect(state.unreadable == ["a": 2, "b": 3])
        _ = applier.apply(MiniAppChangeSet(revision: 5, changes: [Self.put("a", revision: 4), Self.delete("b", revision: 5)]), to: &state)
        #expect(state.unreadable == nil)
        #expect(store.manifest(id: "a") != nil)
    }

    @Test func aConflictVersionThisBuildCannotReadIsNotInstalled() async throws {
        var state = try editedOnPhone()
        state.apps["wasser"]?.conflict = .init(revision: 7, source: "t3-code thread x", manifest: Self.future("wasser"))
        try stateStore.save(state)
        let syncer = syncer(FakeExecutor([]))
        await #expect(throws: MiniAppSyncApplier.Rejection.self) {
            try await syncer.resolve(id: "wasser", keepPhone: false)
        }
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
        #expect(stateStore.load().apps["wasser"]?.conflict?.revision == 7)

        state.apps["wasser"]?.conflict?.manifest = Self.manifest("anders")
        try stateStore.save(state)
        await #expect(throws: MiniAppSyncApplier.Rejection.self) {
            try await syncer.resolve(id: "wasser", keepPhone: false)
        }
        #expect(store.manifest(id: "wasser")?.name == "Lokal")
    }
}

struct T3TaskTests {
    let steps = try! Fixtures.stepsManifest()

    @Test func buildsTheLaunchRequestForTheOrbitProject() throws {
        let requestID = UUID(uuidString: "2B9C7A43-1F7B-4C40-9C7E-58F4B6E2B0D1")!
        let target = T3Target(accountID: "acc_1", orbitProjectID: "mcp:orbit")
        let input = T3TaskRequest.launchInput(instruction: "Zeig zusätzlich die Wochensumme", miniApp: steps, target: target,
                                              clientRequestID: requestID)
        #expect(input["accountId"] == "acc_1")
        let launch = try #require(input["input"])
        #expect(launch["projectId"] == "mcp:orbit")
        #expect(launch["scratch"] == nil)
        #expect(launch["title"] == "Orbit: Steps – Zeig zusätzlich die Wochensumme")
        #expect(launch["workspaceStrategy"] == ["type": "worktree", "baseRef": "origin/main", "startFromOrigin": true])
        #expect(launch["clientRequestId"] == "2b9c7a43-1f7b-4c40-9c7e-58f4b6e2b0d1")
        let message = try #require(launch["message"]?.string)
        #expect(message.contains("Zeig zusätzlich die Wochensumme"))
        #expect(message.contains("id `steps`"))
        #expect(message.contains("tools.orbit.miniapps.put"))
        #expect(message.contains(#"skills({ app: "orbit", name: "orbit-app" })"#))
        #expect(message.contains("PR in"))
    }

    @Test func withoutAnOrbitProjectTheLaunchGoesToNoProject() throws {
        let input = T3TaskRequest.launchInput(title: "t", message: "m", target: T3Target(accountID: "acc_1", orbitProjectID: nil),
                                              clientRequestID: UUID())
        let launch = try #require(input["input"])
        #expect(launch["scratch"] == true)
        #expect(launch["projectId"] == nil)
        #expect(launch["workspaceStrategy"] == nil)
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
        #expect(task.statusTitle == "Starting")

        #expect(T3TaskRequest.readInput(threadID: "th-1", accountID: "acc_1") == ["accountId": "acc_1",
                                                               "input": ["threadId": "th-1", "limit": 1]])
        let read: JSONValue = ["structuredContent": ["thread": ["threadId": "th-1", "title": "Wasserzähler", "status": "completed"], "items": []]]
        let done = try T3TaskRequest.update(task, fromRead: read)
        #expect(done.status == "completed")
        #expect(done.title == "Wasserzähler")
        #expect(!done.isActive)
        #expect(done.statusTitle == "Completed")
    }

    @Test func onlyAFinishedTaskReadsAsDone() {
        func tone(_ status: String) -> T3Task.Tone { T3Task(threadID: "t", title: "T", status: status, createdAt: .now).tone }
        #expect(tone("running") == .active)
        #expect(tone("queued") == .active)
        #expect(tone("waiting") == .waiting)
        #expect(tone("completed") == .done)
        #expect(tone("idle") == .done)
        #expect(tone("failed") == .failed)
        #expect(tone("cancelled") == .stopped)
        #expect(tone("interrupted") == .stopped)
        #expect(tone("something-new") == .stopped)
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
