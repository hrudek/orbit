import Observation
import WatchKit
import WidgetKit

@MainActor
@Observable
final class StepCounter {
    static let shared = StepCounter()

    private(set) var snapshot = StepSnapshot.load()
    private(set) var needsAuthorization = false

    private let reader = StepReader()
    @ObservationIgnored private var started = false

    var isAvailable: Bool {
        reader.isAvailable
    }

    private init() {}

    func start() async {
        guard isAvailable, !started else { return }
        needsAuthorization = await reader.needsAuthorization()
        guard !needsAuthorization, !started else { return }
        started = true
        await reader.observe { await StepCounter.shared.refresh() }
        Self.scheduleBackgroundRefresh()
        await refresh()
    }

    func requestAuthorization() async {
        guard await reader.requestAuthorization() else { return }
        needsAuthorization = false
        await start()
    }

    func refresh() async {
        guard let steps = await reader.todaysSteps() else { return }
        let now = Date.now
        let previous = StepSnapshot.load()
        snapshot = StepSnapshot(steps: steps, date: now)
        snapshot.save()
        // Complication reloads count against the watchOS budget: only ask when the shown value changes.
        if previous.steps(on: now) != steps {
            WidgetCenter.shared.reloadTimelines(ofKind: StepSnapshot.widgetKind)
        }
    }

    /// Fallback for when HealthKit background delivery is throttled.
    static func scheduleBackgroundRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: .now.addingTimeInterval(30 * 60), userInfo: nil) { _ in }
    }
}
