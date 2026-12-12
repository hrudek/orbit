import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    @State private var selection: OrbitDestination?
    @State private var widgetPreview: MiniAppManifest?
    @State private var watch = WatchStatus()
    @State private var keyboard = KeyboardStatus.current()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label("Übersicht", systemImage: "circle.hexagongrid")
                    .tag(OrbitDestination.overview)
                Section("Mini-Apps") {
                    ForEach(model.miniApps) { app in
                        MiniAppRow(app: app)
                            .tag(OrbitDestination.miniApp(app.id))
                    }
                    if model.miniApps.isEmpty {
                        Text("Keine Mini-Apps")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Einrichtung") {
                    ForEach(SetupArea.allCases) { area in
                        SetupRow(area: area, status: status(of: area))
                            .tag(OrbitDestination.setup(area))
                    }
                }
            }
            .navigationTitle("Orbit")
            .safeAreaInset(edge: .bottom) {
                Text("Version \(Bundle.main.marketingVersion)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 8)
            }
        } detail: {
            detail
        }
        .sheet(item: $widgetPreview) { app in
            NavigationStack {
                WidgetGallery(app: app, snapshot: model.snapshot)
                    .toolbar {
                        Button("Fertig") { widgetPreview = nil }
                    }
            }
        }
        .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
            if sizeClass == .regular, selection == nil {
                selection = .overview
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                keyboard = .current()
            }
        }
        .onOpenURL { url in
            if let route = OrbitRoute(url: url) {
                open(route)
            }
        }
        .task {
            watch.start()
            if let route = UserDefaults.standard.string(forKey: "OrbitRoute").flatMap(OrbitRoute.init(route:)) {
                open(route)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .overview:
            OverviewScreen(apps: model.miniApps, snapshot: model.snapshot,
                           statuses: Dictionary(uniqueKeysWithValues: SetupArea.allCases.map { ($0, status(of: $0)) })) {
                selection = $0
            }
        case .miniApp(let id):
            if let app = model.manifest(id: id) {
                MiniAppScreen(app: app, snapshot: model.snapshot) {
                    widgetPreview = app
                }
            } else {
                ContentUnavailableView("Mini-App nicht gefunden", systemImage: "circle.hexagongrid")
            }
        case .setup(.widgets):
            WidgetsScreen(apps: model.miniApps) { widgetPreview = $0 }
        case .setup(.watch):
            WatchScreen(state: watch.state, status: status(of: .watch))
        case .setup(.keyboard):
            KeyboardScreen(status: status(of: .keyboard))
        case nil:
            ContentUnavailableView("Bereich wählen", systemImage: "circle.hexagongrid")
        }
    }

    private func status(of area: SetupArea) -> SetupStatus {
        switch area {
        case .widgets:
            model.miniApps.contains { !$0.widgets.families.isEmpty }
                ? SetupStatus("Bereit", .green)
                : SetupStatus("Keine Widgets", .secondary)
        case .watch:
            switch watch.state {
            case .checking: SetupStatus("Wird geprüft", .secondary)
            case .unsupported: SetupStatus("Nicht verfügbar", .secondary)
            case .notPaired: SetupStatus("Keine Watch", .secondary)
            case .appMissing: SetupStatus("Nicht installiert", .orange)
            case .connected: SetupStatus("Verbunden", .green)
            }
        case .keyboard:
            switch keyboard {
            case .enabled: SetupStatus("Aktiv", .green)
            case .disabled: SetupStatus("Aus", .orange)
            case .unknown: SetupStatus("In Einstellungen prüfen", .secondary)
            }
        }
    }

    private func open(_ route: OrbitRoute) {
        if case .miniApp(let id) = route.destination, model.manifest(id: id) == nil {
            return
        }
        selection = route.destination
        widgetPreview = route.widgetPreview.flatMap { model.manifest(id: $0) }
    }
}

struct MiniAppRow: View {
    let app: MiniAppManifest

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: app.symbol)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(app.tintColor.gradient, in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.headline)
                if let summary = app.summary {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

extension Bundle {
    var marketingVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
