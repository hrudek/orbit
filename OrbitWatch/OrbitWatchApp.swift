import SwiftUI
import WatchKit

@main
struct OrbitWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                StepsView(counter: .shared)
            }
        }
    }
}

@MainActor
final class WatchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        Task { await StepCounter.shared.start() }
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard let refresh = task as? WKApplicationRefreshBackgroundTask else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            Task {
                await StepCounter.shared.start()
                await StepCounter.shared.refreshIfStale()
                StepCounter.scheduleBackgroundRefresh()
                refresh.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}
