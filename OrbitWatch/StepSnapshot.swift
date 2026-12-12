import Foundation

/// Today's step count as cached in the App Group, shared by the Watch app and its complications.
/// The complication falls back to it when HealthKit refuses the query (no access yet, device locked).
/// Later units may move the Watch onto the shared mini-app renderer in Shared/; this file stays watch-local until then.
struct StepSnapshot: Equatable, Sendable {
    static let goal = 10_000
    static let widgetKind = "OrbitSteps"
    private static let stepsKey = "watch.steps.count"
    private static let dateKey = "watch.steps.date"

    var steps: Int
    var date: Date

    func steps(on day: Date) -> Int {
        Calendar.current.isDate(date, inSameDayAs: day) ? steps : 0
    }

    static func progress(_ steps: Int) -> Double {
        min(Double(steps) / Double(goal), 1)
    }

    static func load() -> StepSnapshot {
        guard let defaults = OrbitShared.defaults,
              let date = defaults.object(forKey: dateKey) as? Date else {
            return StepSnapshot(steps: 0, date: .distantPast)
        }
        return StepSnapshot(steps: defaults.integer(forKey: stepsKey), date: date)
    }

    func save() {
        guard let defaults = OrbitShared.defaults else { return }
        defaults.set(steps, forKey: Self.stepsKey)
        defaults.set(date, forKey: Self.dateKey)
    }
}
