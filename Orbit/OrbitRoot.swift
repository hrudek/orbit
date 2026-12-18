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
            if let link = OrbitShared.linkToOpen(in: url) {
                UIApplication.shared.open(link)
            } else {
                route { $0.open(url) }
            }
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

private struct StandaloneApp: View {
    let model: OrbitModel
    let launch: OrbitLaunch
    let close: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = OrbitTheme(night: colorScheme == .dark)
        standalone
            .background(theme.windowFill.ignoresSafeArea())
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
            .overlay(alignment: .topLeading) {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .frame(width: 26, height: 26)
                        .background(.regularMaterial, in: Circle())
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close app")
            }
    }

    @ViewBuilder private var standalone: some View {
        if let app = launch.app(in: model.miniApps) {
            if app.isWebApp {
                WebAppView(app: app, executor: model.executor, health: model, close: close, exit: close)
            } else {
                MiniAppLayout(app: app, snapshot: model.actions.snapshot(model.snapshot, for: app),
                              healthNotice: model.healthNotice(for: app), actions: model.actions,
                              requestAccess: { Task { await model.requestHealthAccess() } },
                              requestRecords: { Task { await model.requestHealthRecordAccess() } }) {
                    EmptyView()
                }
                .modifier(MiniAppActionPrompts(runner: model.actions))
            }
        } else {
            ContentUnavailableView("App not available", systemImage: "square.dashed",
                                   description: Text("This app is no longer installed in Orbit."))
        }
    }
}
