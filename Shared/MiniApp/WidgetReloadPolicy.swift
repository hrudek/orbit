import Foundation

/// Decides when new data is worth a widget reload. WidgetKit grants a daily budget, so the app
/// reloads only when a value changed and either enough time passed or the step goal was reached.
public struct WidgetReloadPolicy: Sendable {
    public var minimumInterval: TimeInterval

    public init(minimumInterval: TimeInterval = 15 * 60) {
        self.minimumInterval = minimumInterval
    }

    /// - Parameters:
    ///   - reloaded: the snapshot the widgets last got, nil if unknown.
    ///   - reloadedAt: when that was.
    ///   - force: the app is leaving the foreground; any change is worth one reload.
    public func shouldReload(from reloaded: DataSnapshot?, at reloadedAt: Date?, to current: DataSnapshot,
                             now: Date, force: Bool = false) -> Bool {
        guard let reloaded, let reloadedAt else { return true }
        let old = DataContext(snapshot: reloaded, date: now)
        let new = DataContext(snapshot: current, date: now)
        let keys = Set(reloaded.points.keys).union(current.points.keys).subtracting([DataKey.stepsUpdated])
        guard keys.contains(where: { old.value(for: $0) != new.value(for: $0) }) else { return false }
        if force || now.timeIntervalSince(reloadedAt) >= minimumInterval {
            return true
        }
        let goal = MiniAppOperand.binding(DataKey.stepsGoal)
        let steps = MiniAppOperand.binding(DataKey.stepsToday)
        return old.fraction(value: steps, goal: goal) < 1 && new.fraction(value: steps, goal: goal) >= 1
    }
}
