import BackgroundTasks
import Foundation

/// Fetches the executor queries in the background (an app refresh task), so widgets update while Orbit is closed.
@MainActor
enum QueryRefreshTask {
    static let identifier = (Bundle.main.bundleIdentifier ?? "dev.rudek.orbit") + ".queries"
    private static var running: BGTask?

    /// Before the app finishes launching.
    static func register() {
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated { run(task) }
        }
    }

    /// Asks iOS for the next run after the shortest refresh interval of the apps' executor queries.
    static func schedule(_ apps: [MiniAppManifest]) {
        guard let minutes = apps.flatMap({ $0.parsedQueries(ExecutorQuery.self) }).map(\.refreshMinutes).min() else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Double(minutes) * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func run(_ task: BGTask) {
        running?.setTaskCompleted(success: false)
        running = task
        let model = OrbitModel.shared
        schedule(model.miniApps)
        let work = Task {
            await model.systemData.refreshExecutorQueries()
            finish(success: !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }

    private static func finish(success: Bool) {
        running?.setTaskCompleted(success: success)
        running = nil
    }
}
