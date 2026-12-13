import Foundation

/// The answer of `orbit.miniapps.changes`.
struct MiniAppChangeSet: Equatable, Sendable {
    struct Change: Equatable, Sendable {
        var id: String
        var revision: Int
        var deleted: Bool
        var source: String?
        var manifest: JSONValue?
    }

    var revision: Int
    var changes: [Change]

    init(revision: Int, changes: [Change]) {
        self.revision = revision
        self.changes = changes
    }

    init(json: JSONValue) throws {
        guard let revision = json["revision"]?.int, let changes = json["changes"]?.array else {
            throw ExecutorError.unreadableResponse("miniapps.changes")
        }
        self.revision = revision
        self.changes = try changes.map { change in
            guard let id = change["id"]?.string else { throw ExecutorError.unreadableResponse("Änderung ohne id") }
            return Change(id: id, revision: change["revision"]?.int ?? revision, deleted: change["deleted"]?.bool ?? false,
                          source: change["source"]?.string, manifest: change["manifest"])
        }
    }
}

/// What the phone knows about Executor: the last revision and which mini-apps came from or went to it.
struct ExecutorSyncState: Codable, Equatable, Sendable {
    struct SyncedApp: Codable, Equatable, Sendable {
        /// Who published it, e.g. "t3-code thread …" or "Orbit iOS".
        var source: String?
        var revision: Int
    }

    var revision = 0
    var apps: [String: SyncedApp] = [:]
    var lastSync: Date?
}

/// The sync state as a JSON file in the app's container (not secret, not read by the extensions).
struct ExecutorSyncStateStore: Sendable {
    var url: URL

    static var shared: ExecutorSyncStateStore {
        ExecutorSyncStateStore(url: OrbitShared.containerURL.appending(path: "executor-sync.json", directoryHint: .notDirectory))
    }

    func load() -> ExecutorSyncState {
        guard let data = try? Data(contentsOf: url) else { return ExecutorSyncState() }
        return (try? Self.decoder.decode(ExecutorSyncState.self, from: data)) ?? ExecutorSyncState()
    }

    func save(_ state: ExecutorSyncState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        try encoder.encode(state).write(to: url, options: .atomic)
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

struct MiniAppSyncReport: Equatable, Sendable {
    struct Skip: Equatable, Sendable {
        var id: String
        var reason: String
    }

    var written: [String] = []
    var deleted: [String] = []
    var skipped: [Skip] = []

    var changedApps: Bool { !written.isEmpty || !deleted.isEmpty }
}

/// Applies changes to the mini-app files. The bundled built-ins always win, every manifest is
/// validated again, and a mini-app that only exists on this phone is never overwritten or deleted.
struct MiniAppSyncApplier: Sendable {
    var store: MiniAppStore
    var builtinIDs: Set<String>

    func apply(_ changeSet: MiniAppChangeSet, to state: inout ExecutorSyncState) -> MiniAppSyncReport {
        var report = MiniAppSyncReport()
        for change in changeSet.changes {
            if let reason = apply(change, to: &state, report: &report) {
                report.skipped.append(.init(id: change.id, reason: reason))
            }
        }
        state.revision = max(state.revision, changeSet.revision)
        return report
    }

    /// Returns why the change was skipped, or nil.
    private func apply(_ change: MiniAppChangeSet.Change, to state: inout ExecutorSyncState,
                       report: inout MiniAppSyncReport) -> String? {
        guard MiniAppValidator.isValidID(change.id) else { return "ungültige ID" }
        guard !builtinIDs.contains(change.id) else { return "eingebaute Mini-App" }
        let local = store.manifest(id: change.id)
        let known = state.apps[change.id] != nil

        if change.deleted {
            guard known else { return local == nil ? nil : "nur auf diesem iPhone" }
            state.apps[change.id] = nil
            if local != nil, (try? store.delete(id: change.id)) != nil {
                report.deleted.append(change.id)
            }
            return nil
        }

        guard let json = change.manifest, let data = try? json.encoded(),
              let manifest = try? MiniAppManifest.decode(data) else { return "Manifest nicht lesbar" }
        guard manifest.id == change.id else { return "Manifest-ID \(manifest.id) passt nicht" }
        if let issue = MiniAppValidator.issues(in: manifest).first { return issue.description }
        if let local {
            guard known else { return "nur auf diesem iPhone" }
            guard local.version <= manifest.version else { return "lokale Version ist neuer" }
        }
        state.apps[change.id] = .init(source: change.source, revision: change.revision)
        guard local != manifest else { return nil }
        do {
            try store.save(manifest)
        } catch {
            return error.localizedDescription
        }
        report.written.append(change.id)
        return nil
    }
}

/// Pulls changes from the orbit app on Executor and publishes this phone's mini-apps there.
struct MiniAppSyncer: Sendable {
    var client: any ExecutorToolCalling
    var applier: MiniAppSyncApplier
    var stateStore: ExecutorSyncStateStore
    var now: @Sendable () -> Date = { .now }

    func sync(approve: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision) async throws -> MiniAppSyncReport {
        var state = stateStore.load()
        let value = try await client.perform(ExecutorConfig.Tool.miniAppChanges,
                                             input: ["sinceRevision": .int(state.revision)], approve: approve)
        let report = applier.apply(try MiniAppChangeSet(json: value), to: &state)
        state.lastSync = now()
        try stateStore.save(state)
        return report
    }

    func publish(_ manifest: MiniAppManifest,
                 approve: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision) async throws {
        let input: JSONValue = ["manifest": try JSONValue.decode(manifest.encoded()), "source": .string(ExecutorConfig.publishSource)]
        let value = try await client.perform(ExecutorConfig.Tool.miniAppPut, input: input, approve: approve)
        var state = stateStore.load()
        let revision = value["revision"]?.int ?? state.apps[manifest.id]?.revision ?? 0
        state.apps[manifest.id] = .init(source: ExecutorConfig.publishSource, revision: revision)
        try stateStore.save(state)
    }
}
