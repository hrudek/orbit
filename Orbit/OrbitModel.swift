import Foundation
import Observation
import os
import WidgetKit

@MainActor
@Observable
final class OrbitModel {
    static let shared = OrbitModel()

    private(set) var miniApps: [MiniAppManifest] = []
    private(set) var snapshot: DataSnapshot
    /// Screenshots and demos: sample data, no permission prompts (launch argument `-OrbitDemoData YES`).
    let demoMode: Bool
    let steps = StepCounter()

    @ObservationIgnored private let miniAppStore = MiniAppStore.shared
    @ObservationIgnored private let snapshotStore = SnapshotStore.shared
    @ObservationIgnored private let reloadPolicy = WidgetReloadPolicy()
    @ObservationIgnored private var lastReload: (snapshot: DataSnapshot, date: Date)?

    private init() {
        demoMode = UserDefaults.standard.bool(forKey: "OrbitDemoData")
        miniAppStore.installBuiltins(from: MiniAppStore.builtinURLs(in: .main))
        miniApps = miniAppStore.all()
        snapshot = snapshotStore.load()
        steps.publish = { [weak self] points in self?.publish(points) }
    }

    func manifest(id: String) -> MiniAppManifest? {
        miniApps.first { $0.id == id }
    }

    /// Called at every launch, also when HealthKit wakes the app in the background.
    func launched() {
        guard !demoMode else { return }
        steps.startObserving()
    }

    func becameActive() async {
        if demoMode {
            publish(DataSnapshot.steps(6_843, at: .now))
            return
        }
        await steps.requestAuthorization()
        steps.startObserving()
        await steps.refresh()
        steps.startLiveUpdates()
    }

    func enteredBackground() {
        steps.stopLiveUpdates()
        reloadWidgetsIfNeeded(force: true)
    }

    private func publish(_ points: [String: DataPoint]) {
        snapshot.merge(points)
        do {
            try snapshotStore.save(snapshot)
        } catch {
            Logger.orbit.error("Saving the data snapshot failed: \(error.localizedDescription)")
        }
        reloadWidgetsIfNeeded(force: false)
    }

    private func reloadWidgetsIfNeeded(force: Bool) {
        let now = Date.now
        guard reloadPolicy.shouldReload(from: lastReload?.snapshot, at: lastReload?.date, to: snapshot, now: now, force: force) else {
            return
        }
        lastReload = (snapshot, now)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
