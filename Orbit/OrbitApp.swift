import Combine
import SwiftUI
import UIKit

@main
struct OrbitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            OrbitRoot(model: .shared)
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
        OrbitModel.shared.launched()
        MetricKitCollector.shared.start()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowApplication { configuration.delegateClass = OrbitSceneDelegate.self }
        return configuration
    }
}

final class OrbitSceneDelegate: NSObject, UIWindowSceneDelegate, ObservableObject {
    @Published var launch = OrbitLaunch()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        launch = OrbitLaunch(connectionURL: options.urlContexts.first?.url)
    }
}
