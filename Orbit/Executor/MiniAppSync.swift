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

/// What the phone knows about Executor: the cursor of the change feed and, per mini-app, the
/// version both sides last agreed on, so a local edit or deletion is never overwritten unseen.
struct ExecutorSyncState: Codable, Equatable, Sendable {
    struct SyncedApp: Codable, Equatable, Sendable {
        /// Who published it, e.g. "t3-code thread …" or "Orbit iOS".
        var source: String?
        /// Executor's revision of the agreed version; 0 while it was never in Executor.
        var revision: Int
        /// `MiniAppFingerprint` of the agreed manifest; nil while it was never in Executor.
        var fingerprint: String?
        /// Deleted on the phone; Executor still has to delete it. Blocks a later put from bringing it back.
        var deletedOnPhone = false
        var conflict: Conflict?
    }

    /// Executor changed a mini-app that was also changed or deleted on the phone.
    struct Conflict: Codable, Equatable, Sendable {
        var revision: Int
        var source: String?
        /// Executor's manifest; nil when Executor deleted it.
        var manifest: JSONValue?
    }

    var revision = 0
    var apps: [String: SyncedApp] = [:]
    var lastSync: Date?

    var conflicts: [String] {
        apps.filter { $0.value.conflict != nil }.keys.sorted()
    }
}

/// FNV-1a over the canonical encoding (sorted keys), to see whether a manifest changed since the last sync.
enum MiniAppFingerprint {
    static func of(_ manifest: MiniAppManifest) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (try? manifest.encoded()) ?? Data() {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}

/// The sync state as a JSON file in the App Group container (not secret; the extensions do not read it).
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
    struct Item: Equatable, Sendable {
        var id: String
        var reason: String
    }

    var written: [String] = []
    var deleted: [String] = []
    var published: [String] = []
    var skipped: [Item] = []
    var conflicts: [Item] = []
    /// Not applied or not pushed; retried on the next sync.
    var failed: [Item] = []
    /// Executor rejected the sign-in while pushing.
    var signInRequired = false

    var changedApps: Bool { !written.isEmpty || !deleted.isEmpty }

    mutating func merge(_ other: MiniAppSyncReport) {
        written += other.written
        deleted += other.deleted
        published += other.published
        skipped += other.skipped
        conflicts += other.conflicts
        failed += other.failed
        signInRequired = signInRequired || other.signInRequired
    }
}

/// Applies Executor's changes to the mini-app files. Built-ins always win, every manifest is validated
/// again, a mini-app that only exists on this phone is never touched, and a mini-app changed or deleted
/// on the phone since the last sync is kept and reported as a conflict.
struct MiniAppSyncApplier: Sendable {
    var store: MiniAppStore
    var builtinIDs: Set<String>

    private enum Outcome {
        case unchanged, written, deleted
        case skipped(String), conflict(String), failed(String)
    }

    /// The cursor only moves past changes that were applied, skipped for good or recorded as a conflict.
    func apply(_ changeSet: MiniAppChangeSet, to state: inout ExecutorSyncState) -> MiniAppSyncReport {
        var report = MiniAppSyncReport()
        var firstFailure: Int?
        for change in changeSet.changes {
            switch apply(change, to: &state) {
            case .unchanged: break
            case .written: report.written.append(change.id)
            case .deleted: report.deleted.append(change.id)
            case .skipped(let reason): report.skipped.append(.init(id: change.id, reason: reason))
            case .conflict(let reason): report.conflicts.append(.init(id: change.id, reason: reason))
            case .failed(let reason):
                report.failed.append(.init(id: change.id, reason: reason))
                firstFailure = min(firstFailure ?? change.revision, change.revision)
            }
        }
        state.revision = max(state.revision, firstFailure.map { $0 - 1 } ?? changeSet.revision)
        return report
    }

    private func apply(_ change: MiniAppChangeSet.Change, to state: inout ExecutorSyncState) -> Outcome {
        guard MiniAppValidator.isValidID(change.id) else { return .skipped("ungültige ID") }
        guard !builtinIDs.contains(change.id) else { return .skipped("eingebaute Mini-App") }
        let local = store.manifest(id: change.id)
        guard var known = state.apps[change.id] else {
            return applyUnknown(change, local: local, to: &state)
        }
        let editedOnPhone = known.deletedOnPhone || local.map { MiniAppFingerprint.of($0) != known.fingerprint } ?? false
        let conflict = ExecutorSyncState.Conflict(revision: change.revision, source: change.source, manifest: change.manifest)

        if change.deleted {
            if known.deletedOnPhone || local == nil {
                state.apps[change.id] = nil
                return .unchanged
            }
            if editedOnPhone {
                known.conflict = conflict
                state.apps[change.id] = known
                return .conflict("in Executor gelöscht, auf dem iPhone geändert")
            }
            do {
                try store.delete(id: change.id)
            } catch {
                return .failed(error.localizedDescription)
            }
            state.apps[change.id] = nil
            return .deleted
        }

        let manifest: MiniAppManifest
        switch validated(change) {
        case .success(let value): manifest = value
        case .failure(let reason): return .skipped(reason.message)
        }
        let remote = MiniAppFingerprint.of(manifest)
        if let local, MiniAppFingerprint.of(local) == remote {
            state.apps[change.id] = .init(source: change.source, revision: change.revision, fingerprint: remote)
            return .unchanged
        }
        if editedOnPhone {
            known.conflict = conflict
            state.apps[change.id] = known
            return .conflict(known.deletedOnPhone ? "auf dem iPhone gelöscht, in Executor geändert" : "auf beiden Seiten geändert")
        }
        do {
            try store.save(manifest)
        } catch {
            return .failed(error.localizedDescription)
        }
        state.apps[change.id] = .init(source: change.source, revision: change.revision, fingerprint: remote)
        return .written
    }

    private func applyUnknown(_ change: MiniAppChangeSet.Change, local: MiniAppManifest?, to state: inout ExecutorSyncState) -> Outcome {
        if change.deleted { return local == nil ? .unchanged : .skipped("nur auf diesem iPhone") }
        let manifest: MiniAppManifest
        switch validated(change) {
        case .success(let value): manifest = value
        case .failure(let reason): return .skipped(reason.message)
        }
        let remote = MiniAppFingerprint.of(manifest)
        if let local {
            guard MiniAppFingerprint.of(local) == remote else { return .skipped("nur auf diesem iPhone") }
            state.apps[change.id] = .init(source: change.source, revision: change.revision, fingerprint: remote)
            return .unchanged
        }
        do {
            try store.save(manifest)
        } catch {
            return .failed(error.localizedDescription)
        }
        state.apps[change.id] = .init(source: change.source, revision: change.revision, fingerprint: remote)
        return .written
    }

    private struct Rejection: Error {
        var message: String
    }

    private func validated(_ change: MiniAppChangeSet.Change) -> Result<MiniAppManifest, Rejection> {
        guard let json = change.manifest, let data = try? json.encoded(),
              let manifest = try? MiniAppManifest.decode(data) else { return .failure(Rejection(message: "Manifest nicht lesbar")) }
        guard manifest.id == change.id else { return .failure(Rejection(message: "Manifest-ID \(manifest.id) passt nicht")) }
        if let issue = MiniAppValidator.issues(in: manifest).first { return .failure(Rejection(message: issue.description)) }
        return .success(manifest)
    }
}

/// Runs operations one after another, also across their suspension points.
actor SerialQueue {
    private var last: Task<Void, Never>?

    func run<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = last
        let task = Task {
            await previous?.value
            return try await operation()
        }
        last = Task { _ = try? await task.value }
        return try await task.value
    }
}

/// Pulls changes from the orbit app on Executor, then pushes this phone's edits and deletions.
/// Every read-modify-write of the sync state runs in one queue.
final class MiniAppSyncer: Sendable {
    let client: any ExecutorToolCalling
    let applier: MiniAppSyncApplier
    let stateStore: ExecutorSyncStateStore
    private let now: @Sendable () -> Date
    private let queue = SerialQueue()

    init(client: any ExecutorToolCalling, applier: MiniAppSyncApplier, stateStore: ExecutorSyncStateStore,
         now: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.applier = applier
        self.stateStore = stateStore
        self.now = now
    }

    typealias Approver = @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision

    /// Pulls first, so a push never replaces a newer version in Executor: that shows up as a conflict instead.
    /// Only a failed pull throws; a failed push is listed in the report and retried on the next sync.
    func sync(push: Bool, approve: @escaping Approver) async throws -> MiniAppSyncReport {
        try await queue.run { [self] in
            var state = stateStore.load()
            var report = try await pull(&state, approve: approve)
            if push {
                let rejected = await pushLocalChanges(&state, report: &report, approve: approve)
                if !rejected.isEmpty {
                    // Executor has a newer version: pulling it again turns the rejection into a conflict.
                    report.merge(try await pull(&state, approve: approve))
                    for id in rejected where state.apps[id]?.conflict == nil {
                        report.failed.append(.init(id: id, reason: "in Executor geändert"))
                    }
                }
            }
            return report
        }
    }

    private func pull(_ state: inout ExecutorSyncState, approve: @escaping Approver) async throws -> MiniAppSyncReport {
        let value = try await client.perform(ExecutorConfig.Tool.miniAppChanges,
                                             input: ["sinceRevision": .int(state.revision)], approve: approve)
        let report = applier.apply(try MiniAppChangeSet(json: value), to: &state)
        state.lastSync = now()
        try stateStore.save(state)
        return report
    }

    /// Pushes every app on its own, so one that keeps failing does not hold back the others.
    /// Returns the ids Executor rejected with `MINIAPP_CONFLICT`.
    private func pushLocalChanges(_ state: inout ExecutorSyncState, report: inout MiniAppSyncReport,
                                  approve: @escaping Approver) async -> [String] {
        var rejected: [String] = []
        for id in state.apps.keys.sorted() {
            guard let known = state.apps[id], known.conflict == nil else { continue }
            do {
                if known.deletedOnPhone {
                    _ = try await client.perform(ExecutorConfig.Tool.miniAppDelete, input: ["id": .string(id)], approve: approve)
                    state.apps[id] = nil
                } else if let local = applier.store.manifest(id: id), MiniAppFingerprint.of(local) != known.fingerprint {
                    let input: JSONValue = ["manifest": try JSONValue.decode(local.encoded()), "source": .string(ExecutorConfig.publishSource),
                                            "baseRevision": .int(known.revision)]
                    let value = try await client.perform(ExecutorConfig.Tool.miniAppPut, input: input, approve: approve)
                    state.apps[id] = .init(source: ExecutorConfig.publishSource, revision: value["revision"]?.int ?? known.revision,
                                           fingerprint: MiniAppFingerprint.of(local))
                    report.published.append(id)
                } else {
                    continue
                }
                try stateStore.save(state)
            } catch ExecutorError.toolFailed(let message) where message.contains(Self.conflictCode) {
                rejected.append(id)
            } catch {
                report.failed.append(.init(id: id, reason: ExecutorService.message(for: error)))
                if error as? ExecutorError == .unauthorized {
                    report.signInRequired = true
                    break
                }
            }
        }
        return rejected
    }

    /// What `orbit.miniapps.put` answers when `baseRevision` is no longer Executor's revision.
    static let conflictCode = "MINIAPP_CONFLICT"

    /// Writes a mini-app saved on the phone. `base` is the version the edit started from: when a sync
    /// replaced it with Executor's newer version meanwhile, the save becomes a conflict instead of
    /// overwriting that version unseen. With `publish` a new mini-app is queued for Executor; a synced
    /// one is pushed on the next sync anyway because its fingerprint changed.
    func save(_ manifest: MiniAppManifest, base: MiniAppManifest?, publish: Bool) async throws {
        try await queue.run { [self] in
            var state = stateStore.load()
            let id = manifest.id
            if var known = state.apps[id] {
                if known.deletedOnPhone {
                    // Recreated after a deletion that was not pushed yet: a new version, not a tombstone.
                    known.deletedOnPhone = false
                    known.fingerprint = nil
                } else if known.conflict == nil, let base, let current = applier.store.manifest(id: id),
                          MiniAppFingerprint.of(current) == known.fingerprint, MiniAppFingerprint.of(base) != known.fingerprint {
                    known.conflict = .init(revision: known.revision, source: known.source, manifest: try JSONValue.decode(current.encoded()))
                }
                state.apps[id] = known
            } else if publish {
                state.apps[id] = .init(revision: 0)
            }
            try applier.store.save(manifest)
            try stateStore.save(state)
        }
    }

    /// Deletes a mini-app on the phone. One Executor has gets a tombstone until the deletion is pushed.
    func delete(id: String) async throws {
        try await queue.run { [self] in
            var state = stateStore.load()
            try applier.store.delete(id: id)
            guard var known = state.apps[id] else { return }
            if known.revision == 0, known.conflict == nil {
                // Never reached Executor: nothing to delete there.
                state.apps[id] = nil
            } else {
                known.deletedOnPhone = true
                state.apps[id] = known
            }
            try stateStore.save(state)
        }
    }

    /// Settles a conflict. `keepPhone` keeps the phone's version, which the next push sends to Executor;
    /// otherwise Executor's version (or deletion) replaces it. Returns whether mini-app files changed.
    func resolve(id: String, keepPhone: Bool) async throws -> Bool {
        try await queue.run { [self] in
            var state = stateStore.load()
            guard var known = state.apps[id], let conflict = known.conflict else { return false }
            var changedFiles = false
            if keepPhone {
                known.revision = conflict.revision
                known.conflict = nil
                if conflict.manifest == nil, !known.deletedOnPhone {
                    known.fingerprint = nil
                }
                state.apps[id] = known
            } else if let json = conflict.manifest {
                let manifest = try MiniAppManifest.decode(json.encoded())
                try applier.store.save(manifest)
                state.apps[id] = .init(source: conflict.source, revision: conflict.revision, fingerprint: MiniAppFingerprint.of(manifest))
                changedFiles = true
            } else {
                if applier.store.manifest(id: id) != nil {
                    try applier.store.delete(id: id)
                    changedFiles = true
                }
                state.apps[id] = nil
            }
            try stateStore.save(state)
            return changedFiles
        }
    }

    func state() -> ExecutorSyncState {
        stateStore.load()
    }
}
