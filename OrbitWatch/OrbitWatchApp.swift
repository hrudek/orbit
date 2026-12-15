import SwiftUI

@main
struct OrbitWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchHome(model: .shared)
        }
    }
}

struct WatchHome: View {
    let model: WatchModel
    @State private var path: [String] = []
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if model.needsHealthAccess {
                    Button("Allow Health access", systemImage: "heart.text.square") {
                        Task { await model.requestHealthAccess() }
                    }
                }
                ForEach(model.miniApps) { app in
                    NavigationLink(value: app.id) {
                        Label(app.name, systemImage: app.symbol)
                            .foregroundStyle(app.tintColor)
                    }
                }
            }
            .overlay {
                if model.miniApps.isEmpty {
                    ContentUnavailableView("No apps", systemImage: "circle.hexagongrid",
                                           description: Text("Open Orbit on your iPhone to sync."))
                }
            }
            .navigationTitle("Orbit")
            .navigationDestination(for: String.self) { id in
                if let app = model.miniApps.first(where: { $0.id == id }) {
                    WatchMiniAppScreen(app: app, snapshot: model.snapshot)
                } else {
                    ContentUnavailableView("App not found", systemImage: "circle.hexagongrid",
                                           description: Text("Open Orbit on your iPhone to sync."))
                }
            }
        }
        .task {
            model.start()
            // Screenshots open a mini-app with `-OrbitMiniApp <id>`.
            if let id = UserDefaults.standard.string(forKey: "OrbitMiniApp") {
                path = [id]
            }
        }
        .onOpenURL { url in
            if let id = OrbitShared.miniAppID(in: url) {
                path = [id]
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                Task { await model.refresh() }
            }
        }
    }
}

/// A mini-app's main layout, drawn by the same renderer as on the phone; a widget-only item has none.
struct WatchMiniAppScreen: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                if app.isWidgetOnly {
                    Text("Only a widget. Add it as a complication on a watch face.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: timeline.date), tint: app.tintColor)
                }
            }
        }
        .navigationTitle(app.name)
    }
}
