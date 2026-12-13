import Foundation
import Observation
import os
import WatchConnectivity
import WidgetKit

/// The watch side of Orbit: the mini-apps and values the phone sent, with Health keys read on the watch.
@MainActor
@Observable
final class WatchModel: NSObject, WCSessionDelegate {
    static let shared = WatchModel()

    private(set) var miniApps: [MiniAppManifest]
    private(set) var snapshot: DataSnapshot
    /// A mini-app reads Health data and the watch has not asked for access yet.
    private(set) var needsHealthAccess = false
    /// Screenshots: sample values, no HealthKit, no phone (launch argument `-OrbitDemoData YES`).
    let demoMode: Bool

    @ObservationIgnored private let store = MiniAppStore.shared
    @ObservationIgnored private let snapshots = SnapshotStore.shared

    override private init() {
        let demoMode = UserDefaults.standard.bool(forKey: "OrbitDemoData")
        let store = MiniAppStore.shared
        if demoMode {
            store.installDemoMiniApps()
        }
        self.demoMode = demoMode
        miniApps = store.all()
        snapshot = demoMode ? DataSnapshot(points: DataSnapshot.steps(6_843, at: .now)) : SnapshotStore.shared.load()
        super.init()
    }

    func start() {
        guard !demoMode, WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// The phone's values, with every Health key the mini-apps read taken from HealthKit on the watch.
    func refresh() async {
        guard !demoMode else { return }
        let now = Date.now
        var values = snapshots.load()
        for manifest in miniApps {
            values = await WidgetData.snapshot(for: manifest, stored: values, at: now)
        }
        snapshot = values
        let requested = await HealthReader().authorizationRequested()
        needsHealthAccess = HealthReader.isAvailable && readsHealth && !requested
    }

    func requestHealthAccess() async {
        do {
            try await HealthReader().requestAuthorization()
        } catch {
            Logger.orbit.error("Health access on the watch failed: \(error.localizedDescription)")
        }
        await refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private var readsHealth: Bool {
        miniApps.contains { $0.dataBindings.contains { $0.hasPrefix("health.") } }
    }

    private func apply(_ payload: WatchPayload) {
        let appsChanged = payload.miniApps != miniApps
        guard appsChanged || payload.snapshot != snapshots.load() else { return }
        do {
            try store.replaceAll(with: payload.miniApps)
            try snapshots.save(payload.snapshot)
        } catch {
            Logger.orbit.error("Saving the phone's mini-apps failed: \(error.localizedDescription)")
        }
        miniApps = store.all()
        if appsChanged {
            WidgetCenter.shared.invalidateConfigurationRecommendations()
        }
        WidgetCenter.shared.reloadAllTimelines()
        Task { await refresh() }
    }

    nonisolated private func receive(_ context: [String: Any]) {
        guard let payload = WatchPayload(context: context) else { return }
        Task { @MainActor in self.apply(payload) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        if !session.receivedApplicationContext.isEmpty {
            receive(session.receivedApplicationContext)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }
}
