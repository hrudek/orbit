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
        QueryRefreshTask.register()
        RefreshQueriesIntent.fetch = { await OrbitModel.shared.systemData.widgetTapped($0) }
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

@MainActor
final class OrbitSceneDelegate: NSObject, UIWindowSceneDelegate, ObservableObject {
    @Published var launch = OrbitLaunch()
    private weak var windowScene: UIWindowScene?
    private weak var orbitWindow: UIWindow?
    private var appWindow: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        windowScene = scene as? UIWindowScene
        launch = OrbitLaunch(connectionURL: options.urlContexts.first?.url)
    }

    // SwiftUI overlays sit below presented sheets. A second window keeps those sheets and their drafts alive.
    func showAppWindow(_ content: some View) {
        guard let windowScene else { return }
        let window = appWindow ?? UIWindow(windowScene: windowScene)
        if appWindow == nil {
            orbitWindow = windowScene.keyWindow
            orbitWindow?.endEditing(true)
            window.windowLevel = UIWindow.Level(UIWindow.Level.normal.rawValue + 1)
            appWindow = window
        }
        let controller = UIHostingController(rootView: content)
        controller.view.accessibilityViewIsModal = true
        window.rootViewController = controller
        window.makeKeyAndVisible()
    }

    func hideAppWindow() {
        guard let appWindow else { return }
        appWindow.isHidden = true
        appWindow.rootViewController = nil
        self.appWindow = nil
        orbitWindow?.makeKey()
        orbitWindow = nil
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        hideAppWindow()
    }
}
