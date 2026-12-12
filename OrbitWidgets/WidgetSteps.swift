import Foundation

/// Today's steps for a widget entry: read from HealthKit when the app has asked for access, else
/// (or when the device is locked and Health data is protected) the snapshot the app last wrote.
enum WidgetSteps {
    static func snapshot(for manifest: MiniAppManifest?, stored: DataSnapshot, at now: Date) async -> DataSnapshot {
        guard let manifest, manifest.dataBindings.contains(where: { $0.hasPrefix("health.steps.") }) else { return stored }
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
