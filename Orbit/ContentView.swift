import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    @State private var selection: OrbitDestination?
    @State private var widgetPreview: MiniAppManifest?
    @State private var watch = WatchStatus()
    @State private var keyboard = KeyboardStatus.current()
    @State private var composer: MiniAppComposer?
    @State private var deleting: MiniAppManifest?
    @State private var t3Task: T3TaskDraft?
    @State private var failure: String?
    @State private var offerDataAccess = false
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
                    Button("Neue Mini-App", systemImage: "plus") { compose(nil) }
                }
                Section("Einrichtung") {
                    ForEach(SetupArea.allCases) { area in
                        SetupRow(area: area, status: status(of: area))
                            .tag(OrbitDestination.setup(area))
                    }
                }
            }
            .navigationTitle("Orbit")
            .refreshable { await model.executor.sync() }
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
        .sheet(item: $composer) { composer in
            MiniAppComposerSheet(composer: composer, provider: model.aiProvider ?? model.aiSettings.provider, snapshot: model.snapshot,
                                 executor: model.executor, current: composer.original.flatMap { model.manifest(id: $0.id) }) {
                save($0, base: composer.original)
            }
        }
        .sheet(isPresented: $offerDataAccess) {
            PermissionsOnboarding(permissions: model.permissions, changed: model.dataAccessChanged) {
                DataAccessOnboarding.markOffered()
                offerDataAccess = false
            }
        }
        .sheet(item: $t3Task) { draft in
            T3TaskSheet(executor: model.executor, miniApp: draft.miniApp, instruction: "")
        }
        .modifier(ExecutorApprovalAlert(executor: model.executor))
        .confirmationDialog("Mini-App löschen?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible, presenting: deleting) { app in
            Button("„\(app.name)“ löschen", role: .destructive) { delete(app) }
        } message: { _ in
            Text("Widgets, die sie zeigen, werden leer.")
        }
        .alert("Fehler", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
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
            offerDataAccess = DataAccessOnboarding.isDue && !model.demoMode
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
                MiniAppScreen(app: app, snapshot: model.snapshot, healthNotice: model.healthNotice(for: app),
                              isBuiltin: model.builtins[app.id] != nil,
                              isModifiedBuiltin: model.isModifiedBuiltin(app), source: model.executor.source(of: app.id),
                              hasConflict: model.executor.hasConflict(app.id), canSendToT3: model.executor.isConnected) { action in
                    switch action {
                    case .showWidgets: widgetPreview = app
                    case .edit: compose(app)
                    case .delete: deleting = app
                    case .restore: perform { try model.restoreBuiltin(id: app.id) }
                    case .sendToT3: t3Task = T3TaskDraft(miniApp: app)
                    case .takeExecutorVersion: Task { await model.executor.resolveConflict(id: app.id, keepPhone: false) }
                    case .requestHealth: Task { await model.requestHealthAccess() }
                    case .requestHealthRecords: Task { await model.requestHealthRecordAccess() }
                    }
                }
            } else {
                ContentUnavailableView("Mini-App nicht gefunden", systemImage: "circle.hexagongrid")
            }
        case .setup(.health):
            HealthScreen(state: model.health.state, status: status(of: .health), recordsRequested: model.health.recordsRequested,
                         requestAccess: { Task { await model.requestHealthAccess() } },
                         requestRecords: { Task { await model.requestHealthRecordAccess() } })
        case .setup(.widgets):
            WidgetsScreen(apps: model.miniApps) { widgetPreview = $0 }
        case .setup(.watch):
            WatchScreen(state: watch.state, status: status(of: .watch))
        case .setup(.keyboard):
            KeyboardScreen(status: status(of: .keyboard))
        case .setup(.permissions):
            PermissionsScreen(permissions: model.permissions, changed: model.dataAccessChanged)
        case .setup(.ai):
            AIProvidersScreen(model: model)
        case .setup(.executor):
            ExecutorScreen(executor: model.executor)
        case nil:
            ContentUnavailableView("Bereich wählen", systemImage: "circle.hexagongrid")
        }
    }

    private func status(of area: SetupArea) -> SetupStatus {
        switch area {
        case .health:
            switch model.health.state {
            case .unavailable: SetupStatus("Nicht verfügbar", .secondary)
            case .notRequested: SetupStatus("Freigeben", .orange)
            case .requested: SetupStatus("Angefragt", .green)
            }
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
        case .permissions:
            model.permissions.status
        case .ai:
            switch model.aiProvider {
            case .appleIntelligence: SetupStatus("Apple Intelligence", .green)
            case .some: SetupStatus("Ready", .green)
            case nil: SetupStatus(model.aiSettings.provider == .appleIntelligence ? "Not available" : "No key", .orange)
            }
        case .executor:
            model.executor.needsSignIn ? SetupStatus("Erneut anmelden", .orange)
                : model.executor.isConnected ? SetupStatus("Verbunden", .green) : SetupStatus("Nicht verbunden", .secondary)
        }
    }

    private func compose(_ original: MiniAppManifest?) {
        composer = MiniAppComposer(original: original, existingIDs: Set(model.miniApps.map(\.id)).union(model.builtins.keys)) {
            try model.makeGenerator()
        }
    }

    private func save(_ manifest: MiniAppManifest, base: MiniAppManifest?) {
        perform {
            try model.save(manifest, base: base)
            composer = nil
            selection = .miniApp(manifest.id)
        }
    }

    private func delete(_ app: MiniAppManifest) {
        Task {
            do {
                try await model.delete(id: app.id)
                if selection == .miniApp(app.id) {
                    selection = horizontalSizeClass == .regular ? .overview : nil
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func perform(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            failure = error.localizedDescription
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

/// A mini-app to send to T3 Code from its menu.
struct T3TaskDraft: Identifiable {
    let id = UUID()
    var miniApp: MiniAppManifest?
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
