import Foundation
import Observation

/// Loads the fleet from Executor and keeps the last report, so the dashboard shows at once and offline.
@MainActor
@Observable
final class FleetModel {
    nonisolated static let tool = "tools.orbit-fleet.current"
    static let interval: Duration = .seconds(60)
    static let retryInterval: Duration = .seconds(10)

    private(set) var fleet: Fleet?
    /// Whether the last load got no answer, so the report cannot count as current.
    private(set) var failed = false

    @ObservationIgnored private let store: FleetStore
    @ObservationIgnored private let timeout: Duration
    @ObservationIgnored private let isConnected: @MainActor () -> Bool
    @ObservationIgnored private let caller: @MainActor () -> (any ExecutorToolCalling)?
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// `isConnected` says whether the user has an Executor connection at all; `caller` is nil while it cannot be used.
    init(store: FleetStore = .standard, timeout: Duration = .seconds(20), isConnected: @escaping @MainActor () -> Bool,
         caller: @escaping @MainActor () -> (any ExecutorToolCalling)?) {
        self.store = store
        self.timeout = timeout
        self.isConnected = isConnected
        self.caller = caller
        if isConnected() { fleet = store.load().flatMap(Fleet.init(json:)) }
    }

    /// Invented machines instead of a connection. `-OrbitDemoFleet` picks `stale` data or `none`.
    static func demo(_ state: String? = UserDefaults.standard.string(forKey: "OrbitDemoFleet")) -> FleetModel {
        let model = FleetModel(isConnected: { false }, caller: { nil })
        model.demoAge = state == "stale" ? 5_400 : 40
        if state != "none" { model.showDemo() }
        return model
    }

    @ObservationIgnored private var demoAge: TimeInterval?

    private func showDemo() {
        fleet = Fleet(json: FleetDemo.report(now: .now, age: demoAge ?? 0))
    }

    func isStale(at now: Date) -> Bool {
        failed || fleet?.isStale(at: now) ?? false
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

    /// Loads the report; a call during a load waits for that one.
    func load() async {
        if demoAge != nil {
            if fleet != nil { showDemo() }
            return
        }
        if let loading { return await loading.value }
        let task = Task { await fetch() }
        loading = task
        await task.value
        loading = nil
    }

    private func fetch() async {
        guard isConnected() else { return forget() }
        guard let caller = caller() else { return failed = true }
        do {
            let result = try await withExecutorTimeout(timeout) { try await caller.call(Self.tool, input: [:]) }
            // Disconnected during the load: the answer belongs to an account that is gone.
            guard isConnected() else { return forget() }
            switch result {
            case .value(let json): try show(json)
            case .approvalRequired(let approval):
                failed = true
                _ = try? await withExecutorTimeout(timeout) { try await caller.resume(approval, decision: .cancel) }
            }
        } catch ExecutorError.toolFailed(let message) where message.hasPrefix("No tool at") {
            forget()
        } catch {
            guard isConnected() else { return forget() }
            failed = true
            log.info("Loading the fleet failed: \(ExecutorService.message(for: error))")
        }
    }

    private func show(_ json: JSONValue) throws {
        if json["available"]?.bool == false || json["machines"]?.array?.isEmpty == true { return forget() }
        guard let next = Fleet(json: json) else { throw ExecutorError.unreadableResponse("no fleet report") }
        failed = false
        guard next != fleet else { return }
        fleet = next
        do {
            try store.save(json)
        } catch {
            log.error("Saving the fleet failed: \(error)")
        }
    }

    private func forget() {
        failed = false
        fleet = nil
        store.remove()
    }

    @ObservationIgnored private let log = OrbitLog(source: .app, category: "fleet")
}

struct FleetStore: Sendable {
    let url: URL

    static var standard: FleetStore {
        FleetStore(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Fleet", directoryHint: .isDirectory).appending(path: "current.json"))
    }

    func load() -> JSONValue? {
        (try? Data(contentsOf: url)).flatMap { try? JSONValue.decode($0) }
    }

    func save(_ report: JSONValue) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try report.encoded().write(to: url, options: .atomic)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
