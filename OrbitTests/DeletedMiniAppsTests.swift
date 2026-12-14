import Foundation
import Testing

struct DeletedMiniAppsTests {
    let url = FileManager.default.temporaryDirectory.appending(path: "orbit-deleted-\(UUID().uuidString).json")

    func manifest(_ id: String, name: String = "Hallo") throws -> MiniAppManifest {
        try MiniAppManifest.decode(MiniAppSyncTests.manifest(id, name: name).encoded())
    }

    @Test func keepsTheNewestEntryPerIDNewestFirst() throws {
        let deleted = DeletedMiniApps(url: url)
        #expect(deleted.entries().isEmpty)
        try deleted.record(try manifest("a", name: "Alt"), source: nil, at: Date(timeIntervalSince1970: 1))
        try deleted.record(try manifest("b"), source: "t3-code orbit-build 1", at: Date(timeIntervalSince1970: 2))
        try deleted.record(try manifest("a", name: "Neu"), source: nil, at: Date(timeIntervalSince1970: 3))
        #expect(deleted.entries().map(\.id) == ["a", "b"])
        #expect(deleted.entry(id: "a")?.manifest.name == "Neu")
        #expect(deleted.entry(id: "b")?.source == "t3-code orbit-build 1")
        try deleted.remove(id: "a")
        #expect(deleted.entries().map(\.id) == ["b"])
    }

    @Test func dropsTheOldestPastTheLimit() throws {
        let deleted = DeletedMiniApps(url: url)
        for index in 0...DeletedMiniApps.limit {
            try deleted.record(try manifest("app-\(index)"), source: nil, at: Date(timeIntervalSince1970: Double(index)))
        }
        #expect(deleted.entries().count == DeletedMiniApps.limit)
        #expect(deleted.entry(id: "app-0") == nil)
        #expect(deleted.entries().first?.id == "app-\(DeletedMiniApps.limit)")
    }
}

extension MiniAppSyncTests {
    @Test func restoringBeforeTheDeletionWasPushedWithdrawsIt() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("wasser", revision: 2)]), to: &state)
        try stateStore.save(state)
        let offline = syncer(FakeExecutor([]))
        let app = try #require(store.manifest(id: "wasser"))
        try await offline.delete(id: "wasser")
        try await offline.restore(app, source: "t3-code thread x", publish: true)
        let restored = try #require(stateStore.load().apps["wasser"])
        #expect(!restored.deletedOnPhone)
        #expect(restored.revision == 2)
        #expect(restored.publishAs == T3AppBuildRequest.restoreSource)
        #expect(store.manifest(id: "wasser") == app)

        let executor = FakeExecutor([Self.changes(2), .value(["revision": 3])])
        let report = try await syncer(executor).sync(push: true) { _ in .accept }
        #expect(report.published == ["wasser"])
        #expect(executor.calls.last?.path == "tools.orbit.miniapps.put")
        #expect(executor.calls.last?.input["baseRevision"] == 2)
        #expect(executor.calls.last?.input["source"] == .string(T3AppBuildRequest.restoreSource))
        let synced = try #require(stateStore.load().apps["wasser"])
        #expect(synced.source == T3AppBuildRequest.restoreSource && synced.publishAs == nil && synced.revision == 3)
    }

    @Test func restoringAfterTheDeletionWasPushedPutsOverIt() async throws {
        var state = ExecutorSyncState()
        _ = applier.apply(MiniAppChangeSet(revision: 2, changes: [Self.put("wasser", revision: 2)]), to: &state)
        try stateStore.save(state)
        let app = try #require(store.manifest(id: "wasser"))
        let executor = FakeExecutor([
            Self.changes(2), .value(["deleted": true, "revision": 3]),
            Self.changes(3, [["id": "wasser", "revision": 3, "deleted": true]]), .value(["revision": 4]),
        ])
        let syncer = syncer(executor)
        try await syncer.delete(id: "wasser")
        _ = try await syncer.sync(push: true) { _ in .accept }
        try await syncer.restore(app, source: nil, publish: true)

        let report = try await syncer.sync(push: true) { _ in .accept }
        #expect(report.conflicts.isEmpty)
        #expect(report.published == ["wasser"])
        #expect(executor.calls.last?.input["baseRevision"] == 3)
        #expect(executor.calls.last?.input["source"] == .string(ExecutorConfig.publishSource))
        #expect(store.manifest(id: "wasser") == app)
    }

    @Test func restoringNeverReplacesAnInstalledApp() async throws {
        let syncer = syncer(FakeExecutor([]))
        try await syncer.save(try local("wasser", name: "Neu"), base: nil, publish: true).value
        await #expect(throws: MiniAppRestoreError.idTaken("wasser")) {
            try await syncer.restore(try local("wasser", name: "Alt"), source: nil, publish: true)
        }
        #expect(store.manifest(id: "wasser")?.name == "Neu")
    }

    @Test func aPhoneOnlyAppIsRestoredWithoutPublishing() async throws {
        let syncer = syncer(FakeExecutor([]))
        try await syncer.restore(try local("privat"), source: nil, publish: false)
        #expect(store.manifest(id: "privat") != nil)
        #expect(stateStore.load().apps.isEmpty)
    }
}
