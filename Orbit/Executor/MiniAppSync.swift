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
    /// More changes follow: ask again with `revision`.
    var hasMore = false

    init(revision: Int, changes: [Change], hasMore: Bool = false) {
        self.revision = revision
        self.changes = changes
        self.hasMore = hasMore
    }

    init(json: JSONValue) throws {
        guard let revision = json["revision"]?.int, let changes = json["changes"]?.array else {
            throw ExecutorError.unreadableResponse("miniapps.changes")
        }
        self.revision = revision
        hasMore = json["hasMore"]?.bool ?? false
        self.changes = try changes.map { change in
            guard let id = change["id"]?.string else { throw ExecutorError.unreadableResponse("change without id") }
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
        /// The source the next put sends instead of Orbit's own, e.g. a T3 Code app restored on the phone, so
        /// its edits keep going to T3 Code. Dropped once the put went through.
        var publishAs: String?

        /// Which sides changed or deleted the app, so Settings can name what each choice does.
        var conflictKind: ConflictKind? {
            guard let conflict else { return nil }
            if conflict.manifest == nil { return .deletedInExecutor }
            return deletedOnPhone ? .deletedOnIPhone : .changedInBoth
        }
    }

    enum ConflictKind: Equatable, Sendable {
        case changedInBoth, deletedInExecutor, deletedOnIPhone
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
    /// Changes this build could not read, by id → revision; the cursor moves past them anyway. A build with
    /// another `reader` fetches them again by id.
    var unreadable: [String: Int]?
    /// The `MiniAppSyncApplier.reader` that last read `unreadable`.
    var reader: String?
    /// Fetches by id of an `unreadable` app that failed in a row; it is given up after `MiniAppSyncer.maxUnreadableFetches`.
    var unreadableFailures: [String: Int]?

    mutating func markUnreadable(_ id: String, revision: Int?) {
        var ids = unreadable ?? [:]
        ids[id] = revision
        unreadable = ids.isEmpty ? nil : ids
    }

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

/// Applies Executor's changes to the mini-app files. Every manifest is validated again, a mini-app that
/// only exists on this phone is never touched, and a mini-app changed or deleted on the phone since the
/// last sync is kept and reported as a conflict.
struct MiniAppSyncApplier: Sendable {
    var store: MiniAppStore
    /// This build's format version and build number; a new one retries what an older one could not read.
    var reader = Self.currentReader

    static let currentReader = "\(MiniAppManifest.currentFormatVersion)/\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")"

    private enum Outcome {
        case unchanged, written, deleted
        case skipped(String), conflict(String), failed(String)
    }

    /// The cursor only moves past changes that were applied, skipped or recorded as a conflict; a manifest
    /// this build cannot read goes to `state.unreadable`.
    func apply(_ changeSet: MiniAppChangeSet, to state: inout ExecutorSyncState) -> MiniAppSyncReport {
        var report = MiniAppSyncReport()
        var firstFailure: Int?
        for change in changeSet.changes {
            state.markUnreadable(change.id, revision: nil)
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
        guard MiniAppValidator.isValidID(change.id) else { return .skipped("invalid id") }
        let local = store.manifest(id: change.id)
        guard var known = state.apps[change.id] else {
            return applyUnknown(change, local: local, to: &state)
        }
        if change.revision <= known.revision {
            if change.deleted, local == nil { state.apps[change.id] = nil }
            return .unchanged
        }
        let editedOnPhone = known.deletedOnPhone || local.map { MiniAppFingerprint.of($0) != known.fingerprint } ?? false
        let conflict = ExecutorSyncState.Conflict(revision: change.revision, source: change.source, manifest: change.manifest)

        if change.deleted {
            if known.revision == 0, known.conflict == nil, !known.deletedOnPhone {
                return .unchanged
            }
            if known.deletedOnPhone || local == nil {
                state.apps[change.id] = nil
                return .unchanged
            }
            if editedOnPhone {
                known.conflict = conflict
                state.apps[change.id] = known
                return .conflict("deleted in Executor, changed on this iPhone")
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
        switch validated(change.manifest, id: change.id) {
        case .success(let value): manifest = value
        case .failure(let reason):
            state.markUnreadable(change.id, revision: change.revision)
            return .skipped(reason.message)
        }
        let remote = MiniAppFingerprint.of(manifest)
        if let local, MiniAppFingerprint.of(local) == remote {
            state.apps[change.id] = .init(source: change.source, revision: change.revision, fingerprint: remote)
            return .unchanged
        }
        if editedOnPhone {
            known.conflict = conflict
            state.apps[change.id] = known
            return .conflict(known.deletedOnPhone ? "deleted on this iPhone, changed in Executor" : "changed on both sides")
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
        switch validated(change.manifest, id: change.id) {
        case .success(let value): manifest = value
        case .failure(let reason):
            state.markUnreadable(change.id, revision: change.revision)
            return .skipped(reason.message)
        }
        let remote = MiniAppFingerprint.of(manifest)
        if let local {
            guard MiniAppFingerprint.of(local) == remote else {
                state.apps[change.id] = .init(revision: 0, conflict: .init(revision: change.revision, source: change.source, manifest: change.manifest))
                return .conflict("gleiche ID auf diesem iPhone")
            }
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

    struct Rejection: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    /// Executor's manifest as this build reads and validates it.
    func validated(_ json: JSONValue?, id: String) -> Result<MiniAppManifest, Rejection> {
        guard let json, let data = try? json.encoded(),
              let manifest = try? MiniAppManifest.decode(data) else { return .failure(Rejection(message: "manifest unreadable")) }
        guard manifest.id == id else { return .failure(Rejection(message: "manifest id \(manifest.id) doesn’t match")) }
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

/// Guards the mini-app files, so a save on the phone and a sync never write them at the same time, and
/// tracks saves whose sync state is not recorded yet, which a push skips.
private final class MiniAppFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var saving: [String: Int] = [:]

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        try lock.withLock(body)
    }

    func beginSaving(_ id: String) {
        saving[id, default: 0] += 1
    }

    func endSaving(_ id: String) {
        withLock {
            saving[id, default: 1] -= 1
            if saving[id] == 0 { saving[id] = nil }
        }
    }

    func isSaving(_ id: String) -> Bool {
        withLock { saving[id] != nil }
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
    private let files = MiniAppFiles()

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
                    report.merge(try await pull(&state, approve: approve))
                    for id in rejected where state.apps[id] != nil && state.apps[id]?.conflict == nil {
                        do {
                            state.apps[id]?.conflict = try await executorVersion(of: id, approve: approve)
                            try stateStore.save(state)
                            report.conflicts.append(.init(id: id, reason: "changed in Executor"))
                        } catch {
                            report.failed.append(.init(id: id, reason: ExecutorService.message(for: error)))
                        }
                    }
                }
            }
            return report
        }
    }

    /// Executor's current version of a mini-app the pull did not bring, or its deletion.
    private func executorVersion(of id: String, approve: @escaping Approver) async throws -> ExecutorSyncState.Conflict {
        do {
            let value = try await client.perform(ExecutorConfig.Tool.miniAppGet, input: ["id": .string(id)], approve: approve)
            return .init(revision: value["revision"]?.int ?? 0, source: value["source"]?.string, manifest: value["manifest"])
        } catch let error as ExecutorError where error.toolMessage.map(Self.isMissing) == true {
            return .init(revision: 0, manifest: nil)
        }
    }

    /// At most this many pages of the change feed per sync; the next sync goes on from the saved cursor.
    static let maxPages = 20

    private func pull(_ state: inout ExecutorSyncState, approve: @escaping Approver) async throws -> MiniAppSyncReport {
        var report = try await retryUnreadable(&state, approve: approve)
        for _ in 0..<Self.maxPages {
            let cursor = state.revision
            let value = try await client.perform(ExecutorConfig.Tool.miniAppChanges, input: ["sinceRevision": .int(cursor)], approve: approve)
            let changes = try MiniAppChangeSet(json: value)
            report.merge(files.withLock { applier.apply(changes, to: &state) })
            state.lastSync = now()
            try stateStore.save(state)
            guard changes.hasMore, state.revision > cursor else { break }
        }
        return report
    }

    /// Syncs in a row that may fail to read an unreadable app again before it is given up (and reported as skipped);
    /// a network or server failure does not count.
    static let maxUnreadableFetches = 5

    /// A new build reads the apps an older one skipped again, each by id with `get`. One that is gone is dropped
    /// (the feed brings its deletion); one whose fetch or write fails is kept for the next sync, up to
    /// `maxUnreadableFetches` times.
    private func retryUnreadable(_ state: inout ExecutorSyncState, approve: @escaping Approver) async throws -> MiniAppSyncReport {
        guard state.reader != applier.reader else { return MiniAppSyncReport() }
        let skipped = state.unreadable ?? [:]
        var kept: [String: Int] = [:]
        var unreachable: Set<String> = []
        var changes: [MiniAppChangeSet.Change] = []
        for (id, revision) in skipped.sorted(by: { $0.key < $1.key }) {
            do {
                let value = try await client.perform(ExecutorConfig.Tool.miniAppGet, input: ["id": .string(id)], approve: approve)
                changes.append(.init(id: id, revision: value["revision"]?.int ?? revision, deleted: false,
                                     source: value["source"]?.string, manifest: value["manifest"]))
            } catch let error as ExecutorError where error.toolMessage.map(Self.isMissing) == true {
            } catch ExecutorError.unauthorized {
                throw ExecutorError.unauthorized
            } catch {
                kept[id] = revision
                if TransientFailure.isTransient(error) { unreachable.insert(id) }
            }
        }
        state.unreadable = nil
        var report = files.withLock { applier.apply(MiniAppChangeSet(revision: state.revision, changes: changes), to: &state) }
        for item in report.failed { kept[item.id] = skipped[item.id] }
        let failures = state.unreadableFailures ?? [:]
        var counted: [String: Int] = [:]
        for (id, revision) in kept {
            let count = (failures[id] ?? 0) + (unreachable.contains(id) ? 0 : 1)
            if count >= Self.maxUnreadableFetches {
                kept[id] = nil
                report.failed.removeAll { $0.id == id }
                report.skipped.append(.init(id: id, reason: "gave up after \(count) failed attempts"))
            } else {
                if count > 0 { counted[id] = count }
                state.markUnreadable(id, revision: revision)
            }
        }
        state.unreadableFailures = counted.isEmpty ? nil : counted
        if kept.isEmpty { state.reader = applier.reader }
        try stateStore.save(state)
        return report
    }

    /// `get`'s answer for an id Executor does not have (any more).
    private static func isMissing(_ message: String) -> Bool {
        message.contains("No app with id") || message.contains("No mini-app with id")
    }

    /// Pushes every app on its own, so one that keeps failing does not hold back the others.
    /// Returns the ids Executor rejected with `MINIAPP_CONFLICT`.
    private func pushLocalChanges(_ state: inout ExecutorSyncState, report: inout MiniAppSyncReport,
                                  approve: @escaping Approver) async -> [String] {
        var rejected: [String] = []
        for id in state.apps.keys.sorted() {
            guard let known = state.apps[id], known.conflict == nil, !files.isSaving(id) else { continue }
            do {
                if known.deletedOnPhone {
                    let value = try await client.perform(ExecutorConfig.Tool.miniAppDelete, input: ["id": .string(id)], approve: approve)
                    state.apps[id] = value["deleted"]?.bool == false ? nil : .init(revision: value["revision"]?.int ?? known.revision)
                } else if let local = files.withLock({ applier.store.manifest(id: id) }), MiniAppFingerprint.of(local) != known.fingerprint {
                    let source = known.publishAs ?? ExecutorConfig.publishSource
                    let input: JSONValue = ["manifest": try JSONValue.decode(local.encoded()), "source": .string(source),
                                            "baseRevision": .int(known.revision)]
                    let value = try await client.perform(ExecutorConfig.Tool.miniAppPut, input: input, approve: approve)
                    state.apps[id] = .init(source: source, revision: value["revision"]?.int ?? known.revision,
                                           fingerprint: MiniAppFingerprint.of(local))
                    report.published.append(id)
                } else {
                    continue
                }
                try stateStore.save(state)
            } catch let error as ExecutorError where error.toolMessage?.contains(Self.conflictCode) == true {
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

    /// Writes a mini-app saved on the phone at once, without waiting for a running sync; the sync state
    /// follows in the queue, and the returned task finishes with it. `base` is the version the edit started
    /// from: when a sync replaced it with Executor's newer version meanwhile, the save becomes a conflict
    /// instead of overwriting that version unseen. With `publish` a new mini-app is queued for Executor; a
    /// synced one is pushed on the next sync anyway because its fingerprint changed.
    @discardableResult
    func save(_ manifest: MiniAppManifest, base: MiniAppManifest?, publish: Bool) throws -> Task<Void, any Error> {
        let id = manifest.id
        let previous = try files.withLock {
            let previous = applier.store.manifest(id: id)
            try applier.store.save(manifest)
            files.beginSaving(id)
            return previous
        }
        return Task { [self] in
            defer { files.endSaving(id) }
            try await queue.run { [self] in
                var state = stateStore.load()
                if var known = state.apps[id] {
                    if known.deletedOnPhone {
                        known.deletedOnPhone = false
                        known.fingerprint = nil
                    } else if known.conflict == nil, let base, let previous,
                              MiniAppFingerprint.of(previous) == known.fingerprint, MiniAppFingerprint.of(base) != known.fingerprint {
                        known.conflict = .init(revision: known.revision, source: known.source, manifest: try JSONValue.decode(previous.encoded()))
                    }
                    state.apps[id] = known
                } else if publish {
                    state.apps[id] = .init(revision: 0)
                }
                try stateStore.save(state)
            }
        }
    }

    /// Brings back a mini-app deleted on this phone. It is written in the queue, so a sync never sees the file
    /// without its state, and never over an installed app with its id. A deletion not yet pushed is withdrawn;
    /// one Executor already has is answered by a put over it. A conflict stays for the person to settle. A T3
    /// Code app keeps a T3 source, offline too, and publishes with `T3AppBuildRequest.restoreSource`.
    func restore(_ manifest: MiniAppManifest, source: String?, publish: Bool) async throws {
        let id = manifest.id
        try await queue.run { [self] in
            var state = stateStore.load()
            try files.withLock {
                guard applier.store.manifest(id: id) == nil else { throw MiniAppRestoreError.idTaken(id) }
                try applier.store.save(manifest)
            }
            let t3 = T3AppBuildRequest.isT3Source(source)
            var known = state.apps[id]
            if known == nil, publish || t3 {
                known = .init(revision: 0)
            }
            if var app = known {
                app.deletedOnPhone = false
                app.fingerprint = nil
                if t3 {
                    app.source = source
                    app.publishAs = T3AppBuildRequest.restoreSource
                }
                state.apps[id] = app
            }
            try stateStore.save(state)
        }
    }

    /// Deletes a mini-app on the phone. One Executor has gets a tombstone until the deletion is pushed.
    func delete(id: String) async throws {
        try await queue.run { [self] in
            var state = stateStore.load()
            try files.withLock { try applier.store.delete(id: id) }
            guard var known = state.apps[id] else { return }
            if known.revision == 0, known.conflict == nil {
                state.apps[id] = nil
            } else {
                known.deletedOnPhone = true
                state.apps[id] = known
            }
            try stateStore.save(state)
        }
    }

    /// Settles a conflict. `keepPhone` keeps the phone's version, which the next push sends to Executor;
    /// otherwise Executor's version (or deletion) replaces it; a version this build cannot read throws and
    /// keeps the conflict. Returns whether mini-app files changed.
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
                let manifest = try applier.validated(json, id: id).get()
                try files.withLock { try applier.store.save(manifest) }
                state.apps[id] = .init(source: conflict.source, revision: conflict.revision, fingerprint: MiniAppFingerprint.of(manifest))
                changedFiles = true
            } else {
                changedFiles = try files.withLock {
                    guard applier.store.manifest(id: id) != nil else { return false }
                    try applier.store.delete(id: id)
                    return true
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

enum MiniAppRestoreError: LocalizedError, Equatable {
    case idTaken(String)

    var errorDescription: String? {
        switch self {
        case .idTaken: "An app with the same id is installed. Delete or rename it first."
        }
    }
}
