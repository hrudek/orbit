import Foundation

/// The data for a widget entry: the snapshot the app last wrote, with the mini-app's Health keys
/// read from HealthKit directly and its `state.*` values. When the device is locked, Health data is protected and the
/// stored values stay.
enum WidgetData {
    static func snapshot(for manifest: MiniAppManifest?, stored: DataSnapshot, at now: Date) async -> DataSnapshot {
        guard let manifest else { return stored }
        var snapshot = await steps(for: manifest, stored: stored, at: now)
        let sources = DataCatalog.healthSources(in: manifest.dataBindings)
        if !sources.isEmpty, HealthReader.isAvailable {
            snapshot.merge(await HealthReader().points(for: sources, now: now))
        }
        // Counters, notes and lists the app's interactive components keep in the App Group.
        return snapshot.with(state: MiniAppStateStore.shared.load(manifest.id), specs: manifest.state, now: now)
    }

    /// Whether the mini-app reads Health data that changes during the day, so its timeline should refresh hourly.
    static func readsHealth(_ manifest: MiniAppManifest?) -> Bool {
        manifest.map { !DataCatalog.healthSources(in: $0.dataBindings).isEmpty } ?? false
    }

    /// Today's steps: from HealthKit when the app has asked for access, else the app's count.
    private static func steps(for manifest: MiniAppManifest, stored: DataSnapshot, at now: Date) async -> DataSnapshot {
        guard manifest.dataBindings.contains(where: { $0.hasPrefix("health.steps.") }) else { return stored }
        let health = HealthStepSource()
        guard health.isAvailable, await health.authorizationRequested(),
              let steps = try? await health.steps(since: Calendar.current.startOfDay(for: now)) else { return stored }
        let context = DataContext(snapshot: stored, date: now)
        // A denied read returns 0; the app's pedometer count may still be higher.
        if let known = context.number(.binding(DataKey.stepsToday)), known >= steps { return stored }
        let goal = context.number(.binding(DataKey.stepsGoal)) ?? DataKey.defaultStepGoal
        var snapshot = stored
        snapshot.merge(DataSnapshot.steps(steps, goal: goal, at: now))
        return snapshot
    }
}
