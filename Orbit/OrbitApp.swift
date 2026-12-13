import SwiftUI
import UIKit

@main
struct OrbitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(model: .shared)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await OrbitModel.shared.becameActive() }
            case .background: OrbitModel.shared.enteredBackground()
            default: break
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // HealthKit background delivery needs the observer registered at every launch.
        OrbitModel.shared.launched()
        MetricKitCollector.shared.start()
        return true
    }
}
