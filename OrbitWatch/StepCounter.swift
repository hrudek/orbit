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
    @ObservationIgnored private var startup: Task<Void, Never>?

    var isAvailable: Bool {
        reader.isAvailable
    }

    private init() {}

    func start() async {
        if startup == nil {
            startup = Task { await begin() }
        }
        await startup?.value
    }

    private func begin() async {
        guard isAvailable else { return }
        needsAuthorization = await reader.needsAuthorization()
        guard !needsAuthorization else {
            startup = nil
            return
        }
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

    func refreshIfStale() async {
        guard Date.now.timeIntervalSince(snapshot.date) > 60 else { return }
        await refresh()
    }

    /// Fallback for when HealthKit background delivery is throttled.
    static func scheduleBackgroundRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: .now.addingTimeInterval(30 * 60), userInfo: nil) { _ in }
    }
}
