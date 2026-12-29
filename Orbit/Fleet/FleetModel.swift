import Foundation
import Observation

/// Loads the fleet from Executor and keeps the last report, so the dashboard shows at once and offline.
@MainActor
@Observable
final class FleetModel {
    nonisolated static let tool = "tools.orbit-fleet.current"
    static let interval: Duration = .seconds(60)
    static let retryInterval: Duration = .seconds(10)

    /// The last report, only while the credential that loaded it is in use.
    var fleet: Fleet? { held.flatMap { $0.owner == owner() ? $0.fleet : nil } }
    /// Whether the last load got no answer, so the report cannot count as current.
    var failed: Bool { failedOwner != nil && failedOwner == owner() }

    let pictures: FleetPictures
    @ObservationIgnored private(set) var loadingPictures: Task<Void, Never>?

    private var held: (owner: String, fleet: Fleet)?
    private var failedOwner: String?

    @ObservationIgnored private let store: FleetStore
    @ObservationIgnored private let timeout: Duration
    @ObservationIgnored private let owner: @MainActor () -> String?
    @ObservationIgnored private let caller: @MainActor () -> (any ExecutorToolCalling)?
    @ObservationIgnored private var loading: (owner: String, task: Task<Void, Never>)?

    /// `owner` names the Executor credential in use, nil without a connection; `caller` is nil while it cannot be used.
    init(store: FleetStore = .standard, pictures: URL? = nil, timeout: Duration = .seconds(20), owner: @escaping @MainActor () -> String?,
         caller: @escaping @MainActor () -> (any ExecutorToolCalling)?) {
        self.store = store
        self.pictures = FleetPictures(folder: pictures ?? store.pictures)
        self.timeout = timeout
        self.owner = owner
        self.caller = caller
        if let owner = owner(), let fleet = store.load(owner: owner).flatMap(Fleet.init(json:)) { held = (owner, fleet) }
    }

    /// Invented machines instead of a connection. `-OrbitDemoFleet` picks `stale` data or `none`, or a folder with a
    /// `report.json` like the answer of `current` and a `pictures` folder with a file per picture id.
    static func demo(_ state: String? = UserDefaults.standard.string(forKey: "OrbitDemoFleet")) -> FleetModel {
        let folder = state.flatMap { $0.hasPrefix("/") ? URL(filePath: $0, directoryHint: .isDirectory) : nil }
        let model = FleetModel(pictures: folder?.appending(path: "pictures"), owner: { demoOwner }, caller: { nil })
        model.demoReport = folder.flatMap { try? JSONValue.decode(Data(contentsOf: $0.appending(path: "report.json"))) }
        model.demoAge = state == "stale" ? 5_400 : 40
        if state != "none" { model.showDemo() }
        return model
    }

    private static let demoOwner = "demo"
    @ObservationIgnored private var demoAge: TimeInterval?
    @ObservationIgnored private var demoReport: JSONValue?

    private func showDemo() {
        let age = demoAge ?? 0
        guard var fleet = Fleet(json: demoReport ?? FleetDemo.report(now: .now, age: age)) else { return }
        let checked = Date.now.addingTimeInterval(-age)
        fleet.network?.checked += checked.timeIntervalSince(fleet.checked)
        fleet.checked = checked
        held = (Self.demoOwner, fleet)
    }

    func isStale(at now: Date) -> Bool {
        failed || fleet?.isStale(at: now) ?? false
    }

    func freshness(of network: FleetNetwork, at now: Date) -> FleetNetwork.Freshness {
        network.freshness(at: now, loadFailed: failed, reportStale: isStale(at: now))
    }

    func networkHasProblem(at now: Date) -> Bool {
        fleet?.network.map { !$0.problems.isEmpty && freshness(of: $0, at: now) == .current } ?? false
    }

    /// Loads now and then about every minute until the task is cancelled; only once when there is no fleet.
    /// The first failure is retried soon.
    func keepCurrent() async {
        while !Task.isCancelled {
            let failedBefore = failed
            await load()
            guard fleet != nil || failed else { return }
            try? await Task.sleep(for: failed && !failedBefore ? Self.retryInterval : Self.interval)
        }
    }

    /// Loads the report; a call during a load with the same credential waits for that one.
    func load() async {
        if demoAge != nil {
            if fleet != nil { showDemo() }
            return
        }
        guard let owner = owner() else { return forget() }
        if let loading, loading.owner == owner { return await loading.task.value }
        let task = Task { await fetch(for: owner) }
        loading = (owner, task)
        await task.value
        if loading?.task == task { loading = nil }
    }

    /// Drops every answer that arrives after the credential changed.
    private func fetch(for owner: String) async {
        guard let caller = caller() else { return failedOwner = owner }
        do {
            let result = try await withExecutorTimeout(timeout) { try await caller.call(Self.tool, input: [:]) }
            guard self.owner() == owner else { return }
            switch result {
            case .value(let json):
                try show(json, for: owner)
                loadPictures(for: owner, from: caller)
            case .approvalRequired(let approval):
                failedOwner = owner
                _ = try? await withExecutorTimeout(timeout) { try await caller.resume(approval, decision: .cancel) }
            }
        } catch {
            guard self.owner() == owner else { return }
            if case ExecutorError.toolFailed(let message) = error, message.hasPrefix("No tool at") { return forget() }
            failedOwner = owner
            log.info("Loading the fleet failed: \(ExecutorService.message(for: error))")
        }
    }

    /// Apart from the report, which never waits for a picture.
    private func loadPictures(for owner: String, from caller: any ExecutorToolCalling) {
        loadingPictures = Task {
            do {
                try await pictures.load { self.owner() == owner ? Set(fleet?.machines.compactMap(\.picture) ?? []) : [] } get: { id in
                    try await withExecutorTimeout(timeout) {
                        try await caller.perform(FleetPictures.tool, input: ["id": .string(id)]) { _ in .cancel }
                    }
                }
            } catch {
                log.info("Loading a machine picture failed: \(ExecutorService.message(for: error))")
            }
        }
    }

    private func show(_ json: JSONValue, for owner: String) throws {
        if json["available"]?.bool == false || json["machines"]?.array?.isEmpty == true { return forget() }
        guard let next = Fleet(json: json) else { throw ExecutorError.unreadableResponse("no fleet report") }
        failedOwner = nil
        guard next != fleet else { return }
        held = (owner, next)
        do {
            try store.save(json, owner: owner)
        } catch {
            log.error("Saving the fleet failed: \(error)")
        }
    }

    private func forget() {
        failedOwner = nil
        held = nil
        store.remove()
        pictures.removeAll()
    }

    @ObservationIgnored private let log = OrbitLog(source: .app, category: "fleet")
}

struct FleetStore: Sendable {
    let url: URL

    static var standard: FleetStore {
        FleetStore(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Fleet", directoryHint: .isDirectory).appending(path: "current.json"))
    }

    var pictures: URL { url.deletingLastPathComponent().appending(path: "Pictures", directoryHint: .isDirectory) }

    /// The saved report, if this credential loaded it.
    func load(owner: String) -> JSONValue? {
        guard let saved = (try? Data(contentsOf: url)).flatMap({ try? JSONValue.decode($0) }),
              saved["owner"]?.string == owner else { return nil }
        return saved["report"]
    }

    func save(_ report: JSONValue, owner: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONValue.object(["owner": .string(owner), "report": report]).encoded().write(to: url, options: .atomic)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
