import Foundation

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

struct ApprovingToolCaller: ExecutorToolCalling {
    let base: any ExecutorToolCalling
    let approve: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision

    func call(_ path: String, input: JSONValue) async throws -> ExecutorToolResult {
        .value(try await base.perform(path, input: input, approve: approve))
    }

    func resume(_ approval: ExecutorApproval, decision: ExecutorApproval.Decision) async throws -> ExecutorToolResult {
        try await base.resume(approval, decision: decision)
    }
}

struct OrbitAppTraits: Codable, Equatable, Sendable {
    var needsT3: Bool

    init(needsT3: Bool) {
        self.needsT3 = needsT3
    }

    init(files: [ExecutorSourceFile]) {
        needsT3 = files.contains { file in
            if file.path == OrbitPackage.indexPath {
                return !OrbitPackage.isStubIndex(file.content)
            }
            return file.path.hasPrefix(OrbitPackage.publicPrefix) && !file.path.hasPrefix(OrbitPackage.vendorPrefix)
        }
    }
}

struct OrbitAppTraitsStore: Sendable {
    var url: URL

    static var shared: OrbitAppTraitsStore {
        OrbitAppTraitsStore(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "OrbitAppTraits.json", directoryHint: .notDirectory))
    }

    func load() -> [String: OrbitAppTraits] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: OrbitAppTraits].self, from: data)) ?? [:]
    }

    func set(_ traits: OrbitAppTraits?, for orbitID: String) {
        var all = load()
        all[orbitID] = traits
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: url, options: .atomic)
    }
}

extension OrbitPackage {
    static let vendorPrefix = publicPrefix + "vendor/"

    static func isStubIndex(_ content: String) -> Bool {
        content.filter { !$0.isWhitespace } == defaultIndex.filter { !$0.isWhitespace }
    }
}

struct OrbitSyncReport: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        var id: String
        var name: String
        var reason: String
    }

    var installed: [String] = []
    var removed: [String] = []
    var skipped: [Item] = []
    var failed: [Item] = []
    var published: [String] = []

    var changedApps: Bool { !installed.isEmpty || !removed.isEmpty || !published.isEmpty }
}

final class OrbitAppSyncer: Sendable {
    let apps: ExecutorAppsClient
    let store: OrbitAppStore
    let traits: OrbitAppTraitsStore
    private let log: @Sendable (String) -> Void
    private let queue = SerialQueue()
    private let rejected = Rejected()

    init(apps: ExecutorAppsClient, store: OrbitAppStore, traits: OrbitAppTraitsStore,
         log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.apps = apps
        self.store = store
        self.traits = traits
        self.log = log
    }

    struct Plan: Equatable, Sendable {
        var install: [ExecutorApp] = []
        var remove: [String] = []
    }

    static func plan(remote: [ExecutorApp], installed: [String: OrbitInstall]) -> Plan {
        var plan = Plan()
        var live = Set<String>()
        for app in remote where OrbitPackage.isOrbitSlug(app.slug) {
            guard let orbitID = OrbitPackage.orbitID(executorAppID: app.id) else { continue }
            live.insert(orbitID)
            guard let version = app.activeVersion else { continue }
            if installed[orbitID]?.deploymentID != version { plan.install.append(app) }
        }
        plan.remove = installed.keys.filter { !live.contains($0) }.sorted()
        return plan
    }

    private static func isBinaryEntry(_ error: any Error) -> Bool {
        guard let error = error as? ExecutorError, case .unsupportedSourceEntry = error else { return false }
        return true
    }

    func installedRecords() -> [String: OrbitInstall] {
        Dictionary(uniqueKeysWithValues: store.installedIDs().compactMap { id in store.current(id).map { (id, $0.install) } })
    }

    func sync() async throws -> OrbitSyncReport {
        try await queue.run { [self] in
            store.reconcile()
            let remote = try await apps.list()
            let organization = try await apps.organization()
            let plan = Self.plan(remote: remote, installed: installedRecords())
            var report = OrbitSyncReport()
            for orbitID in plan.remove {
                do {
                    try store.remove(orbitID)
                    traits.set(nil, for: orbitID)
                    report.removed.append(orbitID)
                } catch {
                    report.failed.append(.init(id: orbitID, name: orbitID, reason: ExecutorService.message(for: error)))
                }
            }
            for app in plan.install {
                guard let version = app.activeVersion, let orbitID = OrbitPackage.orbitID(executorAppID: app.id) else { continue }
                if rejected.contains(app.id, version) { continue }
                do {
                    try await install(app, version: version, organization: organization)
                    report.installed.append(orbitID)
                } catch {
                    let reason = ExecutorService.message(for: error)
                    if error is OrbitPackage.Rejection || error is OrbitAppStore.Failure || Self.isBinaryEntry(error) {
                        rejected.insert(app.id, version)
                        log("Sync: skipped \(app.slug) \(version): \(reason)")
                        report.skipped.append(.init(id: orbitID, name: app.name, reason: reason))
                    } else {
                        log("Sync: \(app.slug) failed, retried next sync: \(reason)")
                        report.failed.append(.init(id: orbitID, name: app.name, reason: reason))
                    }
                }
            }
            return report
        }
    }

    @discardableResult
    func install(_ app: ExecutorApp, version: String, organization: String? = nil) async throws -> OrbitInstalledApp {
        let source = try await apps.deployedSource(app: app.id, version: version)
        var org = organization
        if org == nil { org = try await apps.organization() }
        let installed = try store.install(source.files, as: OrbitInstall(
            organization: org ?? "", executorAppID: app.id, slug: app.slug,
            deploymentID: source.id, sourceCommit: source.sourceCommit))
        traits.set(OrbitAppTraits(files: source.files), for: installed.orbitID)
        return installed
    }

    func installActive(appID: String) async throws -> OrbitInstalledApp? {
        guard let app = try await apps.list().first(where: { $0.id == appID }), let version = app.activeVersion,
              let orbitID = OrbitPackage.orbitID(executorAppID: appID) else { return nil }
        if let current = store.current(orbitID), current.install.deploymentID == version { return current }
        return try await install(app, version: version)
    }

    func remove(orbitID: String) async throws {
        try await queue.run { [self] in
            guard let installed = store.current(orbitID) else { throw OrbitAppStore.Failure.invalidAppID(orbitID) }
            try await apps.remove(app: installed.install.executorAppID)
            try store.remove(orbitID)
            traits.set(nil, for: orbitID)
        }
    }

    func serialized<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await queue.run(operation)
    }
}

private final class Rejected: @unchecked Sendable {
    private let lock = NSLock()
    private var versions = Set<String>()

    func contains(_ app: String, _ version: String) -> Bool { lock.withLock { versions.contains(app + "/" + version) } }
    func insert(_ app: String, _ version: String) { _ = lock.withLock { versions.insert(app + "/" + version) } }
}
