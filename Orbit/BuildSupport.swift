import Foundation
import UIKit
import UserNotifications

/// The app side of builds: saving, the data access check, an iOS background
/// task so a running build can finish shortly after the app leaves the screen (iOS may still suspend a long
/// one), and a local notification when a build finishes while Orbit is not on screen.
extension OrbitModel {
    private static let notificationsAskedKey = "builds.notificationsAsked"

    func configureBuilds() {
        let log = OrbitLog(source: .app, category: "builds")
        builds.log = { log.info($0) }
        builds.save = { [weak self] manifest, base in try self?.save(manifest, base: base) }
        builds.takenIDs = { [weak self] in Set(self?.miniApps.map(\.id) ?? []) }
        builds.missingAccess = { [weak self] manifest in
            guard let self, !demoMode else { return [] }
            await permissions.refresh()
            let needed = Set(manifest.dataBindings.compactMap(ChatData.permission(for:)))
            return Permission.allCases.filter { needed.contains($0) && !(permissions.access[$0]?.allowsReading ?? true) }
        }
        builds.beginBackgroundTask = {
            let token = BackgroundTaskToken()
            token.identifier = UIApplication.shared.beginBackgroundTask(withName: "App build") {
                MainActor.assumeIsolated { token.end() }
            }
            return { token.end() }
        }
        builds.movedToBackground = { [weak self] in self?.askForBuildNotificationsOnce() }
        if !demoMode {
            builds.t3 = ExecutorT3AppBuilds(executor: executor) { [weak self] id in self?.manifest(id: id) }
        }
        builds.finished = { build in
            guard UIApplication.shared.applicationState != .active else { return }
            Self.notify(build)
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
            content.body = "Open Orbit to retry."
        }
        content.sound = .default
        let request = UNNotificationRequest(identifier: build.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// One `beginBackgroundTask`, ended exactly once: when the build finishes or iOS runs out of time.
@MainActor
private final class BackgroundTaskToken {
    var identifier = UIBackgroundTaskIdentifier.invalid

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
