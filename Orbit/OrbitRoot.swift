import AppIntents
import SwiftUI

struct OrbitRoot: View {
    let model: OrbitModel
    @EnvironmentObject private var scene: OrbitSceneDelegate
    @Environment(\.colorScheme) private var colorScheme
    @State private var returnedHome = false

    var body: some View {
        Group {
            if let id = scene.launch.appID {
                let theme = OrbitTheme(night: colorScheme == .dark)
                standalone
                    .id(id)
                    .background(theme.windowFill.ignoresSafeArea())
                    .environment(\.orbitTheme, theme)
                    .tint(theme.accent)
                    .overlay(alignment: .topTrailing) {
                        Button("Close", systemImage: "xmark", action: close)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .orbitHitTarget()
                            .padding(.trailing, 8)
                    }
            } else {
                ContentView(model: model, pendingURL: $scene.launch.pendingURL, initialLaunch: !returnedHome)
            }
        }
        .onOpenURL { url in
            route { $0.open(url) }
        }
        .onAppIntentExecution(OpenOrbitAppIntent.self) { intent in
            route { $0.openApp(intent.target.id) }
        }
    }

    @ViewBuilder private var standalone: some View {
        if let app = scene.launch.app(in: model.miniApps) {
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

    private func close() {
        route { $0 = OrbitLaunch() }
    }

    private func route(_ update: (inout OrbitLaunch) -> Void) {
        var next = scene.launch
        update(&next)
        guard next != scene.launch else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if scene.launch.appID != nil { returnedHome = true }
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
