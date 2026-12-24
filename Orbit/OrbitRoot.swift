import AppIntents
import SwiftUI

struct OrbitRoot: View {
    let model: OrbitModel
    @EnvironmentObject private var scene: OrbitSceneDelegate
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if scene.launch.shell != .unmounted {
                ContentView(model: model, pendingURL: $scene.launch.pendingURL, initialLaunch: scene.launch.shell == .initial)
                    .environment(\.orbitCovered, scene.launch.overlayAppID != nil)
            } else if let id = scene.launch.appID {
                StandaloneApp(model: model, launch: scene.launch) { route { $0.closeApp() } }
                    .id(id)
            } else {
                Color(uiColor: .systemBackground).ignoresSafeArea()
            }
        }
        .task(id: phase) {
            guard phase == .active, scene.launch.awaitingRoute else { return }
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { route { $0.finishLaunching() } }
        }
        .onChange(of: scene.launch.overlayAppID) { _, id in
            if let id {
                scene.showAppWindow(StandaloneApp(model: model, launch: scene.launch) { [weak scene] in
                    guard let scene, scene.launch.overlayAppID == id else { return }
                    scene.launch.closeApp()
                })
            } else {
                scene.hideAppWindow()
            }
        }
        .onOpenURL { url in
            route { $0.open(url) }
        }
        .onAppIntentExecution(OpenOrbitAppIntent.self) { intent in
            route { $0.openApp(intent.target.id) }
        }
    }

    private func route(_ update: (inout OrbitLaunch) -> Void) {
        var next = scene.launch
        update(&next)
        guard next != scene.launch else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            scene.launch = next
            if next.appID != nil {
                model.actions.grantRequest?.reply(false)
                model.actions.grantRequest = nil
                model.actions.confirmation?.reply(false)
                model.actions.confirmation = nil
                model.actions.banner = nil
            }
        }
    }
}

/// One app without the shell, opened from a Home Screen icon or the Open App intent.
private struct StandaloneApp: View {
    let model: OrbitModel
    let launch: OrbitLaunch
    let close: () -> Void

    var body: some View {
        let app = launch.app(in: model.miniApps)
        RunningApp(app: app, model: model, close: close)
            .background(Color.orbitCanvas.ignoresSafeArea())
            .modifier(ExecutorApprovalAlert(executor: model.executor, active: true))
            .tint(.orbitInk)
            .accessibilityAction(.escape, close)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 0) {
                    control("xmark", label: "Close app", action: close)
                    if let app, WebAppHistory.shared.canGoBack(app.id) {
                        control("chevron.backward", label: "Back in \(app.name)") { WebAppHistory.shared.goBack(app.id) }
                    }
                }
            }
    }

    private func control(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(width: 26, height: 26)
                .background(.regularMaterial, in: Circle())
                .orbitHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
