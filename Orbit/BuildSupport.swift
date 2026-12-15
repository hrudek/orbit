import BackgroundTasks
import Foundation
import UIKit
import UserNotifications

/// The app side of builds: saving, the data access check, background time so a running build goes on after Orbit
/// leaves the screen (a continued processing task with the system's progress UI, else a short background task),
/// the saved list of running builds, and a local notification when a build finishes while Orbit is not on screen.
extension OrbitModel {
    private static let notificationsAskedKey = "builds.notificationsAsked"

    func configureBuilds() {
        let log = OrbitLog(source: .app, category: "builds")
        builds.log = { log.info($0) }
        builds.save = { [weak self] manifest, base, baseVersion in
            guard let self else { throw CancellationError() }
            return try await publish(manifest, base: base, baseVersion: baseVersion)
        }
        builds.installedVersion = { [weak self] id in self?.executor.editBase(of: id) }
        builds.takenIDs = { [weak self] in self?.reservedMiniAppIDs ?? [] }
        builds.missingAccess = { [weak self] manifest in
            guard let self, !demoMode else { return [] }
            await permissions.refresh()
            let needed = Set(manifest.dataBindings.compactMap(ChatData.permission(for:)))
            return Permission.allCases.filter { needed.contains($0) && !(permissions.access[$0]?.allowsReading ?? true) }
        }
        builds.beginBackgroundWork = { title, expired in
            BuildBackgroundTask.begin(title: title, log: log, expired: expired)
        }
        builds.isAppActive = { UIApplication.shared.applicationState == .active }
        builds.makeGenerator = { [weak self] in
            guard let self else { throw CancellationError() }
            return try makeGenerator()
        }
        builds.movedToBackground = { [weak self] in self?.askForBuildNotificationsOnce() }
        if !demoMode {
            builds.agent = ExecutorAgentAppBuilds(executor: executor, manifest: { [weak self] id in self?.manifest(id: id) })
        }
        builds.finished = { build in
            guard UIApplication.shared.applicationState != .active else { return }
            Self.notify(build)
        }
        if !demoMode {
            builds.store = BuildFileStore.standard
            builds.restore()
        }
    }

    /// Only the first time a build goes to the background.
    private func askForBuildNotificationsOnce() {
        guard !demoMode, !UserDefaults.standard.bool(forKey: Self.notificationsAskedKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.notificationsAskedKey)
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    private static func notify(_ build: MiniAppBuild) {
        let content = UNMutableNotificationContent()
        if build.state == .done {
            content.title = "\(build.title) is ready"
            content.body = "Your new app is in Apps."
        } else {
            content.title = "Building \(build.title) failed"
            content.body = (build.failure.map { $0 + " " } ?? "") + "Open Orbit to retry."
        }
        content.sound = .default
        let request = UNNotificationRequest(identifier: build.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Background time for one running build. It asks for a `BGContinuedProcessingTask` (iOS shows its progress and
/// lets it run on after Orbit leaves the screen) and holds a `beginBackgroundTask` until that starts, or instead
/// of it when iOS does not grant one. When the time runs out, `expired` pauses the build; it resumes when Orbit is
/// active again.
@MainActor
final class BuildBackgroundTask {
    private static let prefix = (Bundle.main.bundleIdentifier ?? "dev.rudek.orbit") + ".build."

    private let expired: @MainActor () -> Void
    private let log: OrbitLog
    private var continued: BGContinuedProcessingTask?
    private var fallback = UIBackgroundTaskIdentifier.invalid
    private var fraction = 0.0
    private var step = ""
    private var ended = false
    private var ticker: Task<Void, Never>?

    private init(log: OrbitLog, expired: @escaping @MainActor () -> Void) {
        self.log = log
        self.expired = expired
    }

    static func begin(title: String, log: OrbitLog, expired: @escaping @MainActor () -> Void) -> BuildBackgroundWork {
        let hold = BuildBackgroundTask(log: log, expired: expired)
        hold.start(title: title)
        return BuildBackgroundWork(progress: { hold.progress($0, step: $1) }, end: { hold.end(success: $0) })
    }

    private func start(title: String) {
        beginFallback()
        // The identifier matches BGTaskSchedulerPermittedIdentifiers ("<bundle id>.build.*"); continued processing
        // tasks may register their handler when the work starts.
        let identifier = Self.prefix + UUID().uuidString.lowercased()
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask, let self else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.launched(task)
            }
        }
        guard registered else {
            log.info("Build: continued processing not registered, using a background task")
            return
        }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: "Building \(title)", subtitle: BuildState.writing.title)
        // Start now or not at all: the short background task covers the build when iOS has no room.
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            log.info("Build: continued processing refused (\(error.localizedDescription)), using a background task")
        }
    }

    private func launched(_ task: BGContinuedProcessingTask) {
        guard !ended else {
            task.setTaskCompleted(success: true)
            return
        }
        continued = task
        task.progress.totalUnitCount = 100
        task.expirationHandler = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.continuedExpired() } }
        }
        log.info("Build: running as continued processing task")
        endFallback()
        report()
        // iOS expires a task that shows no progress: while the model writes, creep toward the next step.
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                self?.creep()
            }
        }
    }

    private func progress(_ fraction: Double, step: String) {
        self.fraction = max(self.fraction, fraction)
        self.step = step
        report()
    }

    private func creep() {
        fraction = min(fraction + 0.01, 0.95)
        report()
    }

    private func report() {
        guard let continued else { return }
        continued.progress.completedUnitCount = max(continued.progress.completedUnitCount, Int64(fraction * 100))
        if !step.isEmpty { continued.updateTitle(continued.title, subtitle: step) }
    }

    /// The owner stopped it in the system UI, or iOS needs the time back.
    private func continuedExpired() {
        guard !ended else { return }
        if UIApplication.shared.applicationState == .active {
            // Refused on the spot (no room for it): the build runs on in the foreground.
            continued?.setTaskCompleted(success: false)
            continued = nil
            ticker?.cancel()
            beginFallback()
            return
        }
        log.info("Build: continued processing task expired")
        continued?.setTaskCompleted(success: false)
        continued = nil
        ticker?.cancel()
        expired()
    }

    private func beginFallback() {
        guard fallback == .invalid else { return }
        fallback = UIApplication.shared.beginBackgroundTask(withName: "App build") { [weak self] in
            MainActor.assumeIsolated { self?.fallbackExpired() }
        }
    }

    private func fallbackExpired() {
        endFallback()
        guard !ended, continued == nil else { return }
        log.info("Build: background time ran out")
        expired()
    }

    private func endFallback() {
        guard fallback != .invalid else { return }
        UIApplication.shared.endBackgroundTask(fallback)
        fallback = .invalid
    }

    private func end(success: Bool) {
        guard !ended else { return }
        ended = true
        ticker?.cancel()
        if let continued {
            if success { continued.progress.completedUnitCount = continued.progress.totalUnitCount }
            continued.setTaskCompleted(success: success)
        }
        continued = nil
        endFallback()
    }
}
