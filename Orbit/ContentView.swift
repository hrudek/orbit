import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    /// Home is the root; mini-apps, Apps, Settings and settings pages open on top as windows.
    @State private var path: [OrbitDestination] = []
    @State private var drawerOpen = false
    @State private var prompt = ""
    @AppStorage(Appearance.designKey) private var design = OrbitDesign.default
    @AppStorage(Appearance.wallpaperKey) private var wallpaper = WallpaperChoice.automatic
    @State private var widgetPreview: MiniAppManifest?
    @State private var composer: MiniAppComposer?
    /// The chat behind the prompt field, and the builder it opens on top of itself.
    @State private var chat: ChatSession?
    @State private var chatComposer: MiniAppComposer?
    /// The list of background builds.
    @State private var buildsShown = false
    @State private var buildsComposer: MiniAppComposer?
    @State private var deleting: MiniAppManifest?
    @State private var t3Task: T3TaskDraft?
    @State private var failure: String?
    @State private var offerDataAccess = false
    /// Logs open as a sheet: the screen brings its own navigation, toolbar and search.
    @State private var logsShown = false
    @Environment(\.colorScheme) private var colorScheme

    private var theme: OrbitTheme {
        OrbitTheme(design: design, night: colorScheme == .dark)
    }

    var body: some View {
        GeometryReader { geometry in
            // The inner (unfolded) display is big in both orientations (about 700 × 1000 pt); the outer display
            // and a phone, also in landscape, are not.
            let wide = min(geometry.size.width, geometry.size.height) >= 560 && geometry.size.width >= 600
            // The iPhone Duo's system column is a trailing inset in portrait, which other iPhones don't have.
            let column = wide || (geometry.safeAreaInsets.trailing > 20 && geometry.size.height > geometry.size.width)
            shell(wide: wide, column: column, size: geometry.size)
        }
        .environment(\.orbitTheme, theme)
        .tint(theme.accent)
        .sheet(item: $widgetPreview) { app in
            NavigationStack {
                WidgetGallery(app: app, snapshot: model.snapshot)
                    .toolbar {
                        Button("Done") { widgetPreview = nil }
                    }
            }
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
        }
        .sheet(item: $composer) { composer in
            composerSheet(composer) { save($0, base: composer.original) }
        }
        .sheet(item: $chat) { session in
            ChatSheet(session: session, provider: model.aiProvider ?? model.aiSettings.provider, composer: $chatComposer,
                      openDataAccess: {
                          chat = nil
                          navigate(.setup(.permissions))
                      }) { composer in
                composerSheet(composer) { manifest in
                    perform {
                        try model.save(manifest, base: composer.original)
                        chatComposer = nil
                        chat = nil
                        navigate(.miniApp(manifest.id))
                    }
                }
            }
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
        }
        .sheet(isPresented: $buildsShown) {
            BuildsSheet(queue: model.builds,
                        makeComposer: { build in
                            MiniAppComposer(watching: build, queue: model.builds,
                                            existingIDs: Set(model.miniApps.map(\.id))) { try model.makeGenerator() }
                        },
                        composer: $buildsComposer,
                        openMiniApp: { id in
                            buildsShown = false
                            if let build = model.builds.background.first(where: { $0.manifest?.id == id }) {
                                model.builds.dismiss(build)
                            }
                            navigate(.miniApp(id))
                        },
                        openDataAccess: {
                            buildsShown = false
                            navigate(.setup(.permissions))
                        }) { composer in
                composerSheet(composer) { manifest in
                    perform {
                        try model.save(manifest, base: composer.original)
                        buildsComposer = nil
                        buildsShown = false
                        navigate(.miniApp(manifest.id))
                    }
                }
            }
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
        }
        .sheet(isPresented: $logsShown) {
            LogsScreen(model: model, logs: .shared)
                .tint(theme.accent)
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
        .confirmationDialog("Delete mini-app?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible, presenting: deleting) { app in
            Button("Delete “\(app.name)”", role: .destructive) { delete(app) }
        } message: { _ in
            Text("Widgets that show it become empty.")
        }
        .alert("Error", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
        .onOpenURL { url in
            if url.isFileURL {
                logsShown = true
                Task { await LogsModel.shared.importFiles([url]) }
            } else if let route = OrbitRoute(url: url) {
                open(route)
            }
        }
        .task {
            offerDataAccess = DataAccessOnboarding.isDue && !model.demoMode
            if let route = UserDefaults.standard.string(forKey: "OrbitRoute").flatMap(OrbitRoute.init(route:)) {
                open(route)
            }
        }
    }

    @ViewBuilder private func shell(wide: Bool, column: Bool, size: CGSize) -> some View {
        let showsSidebar = wide && design == .bergsee
        ZStack(alignment: .leading) {
            WallpaperView(design: design, choice: wallpaper,
                          display: WallpaperDisplay(width: size.width, height: size.height))
            HStack(spacing: 0) {
                if showsSidebar {
                    OrbitSidebar(content: sidebarContent)
                        .frame(width: theme.sidebarWidth)
                        .orbitSurface(.panel, radius: theme.windowRadius - 6)
                        .padding(10)
                } else if wide {
                    OrbitRail(content: sidebarContent, needsAttention: needsAttention) { setDrawer(true) }
                        .padding(10)
                }
                NavigationStack(path: $path) {
                    OrbitHome(design: design, wide: wide, apps: model.miniApps, prompt: $prompt,
                              needsAttention: needsAttention,
                              actions: HomeActions(openDrawer: { setDrawer(true) }, open: navigate, newMiniApp: { compose(nil) },
                                                   submit: submitPrompt))
                        .overlay(alignment: .top) {
                            BuildPill(queue: model.builds) { buildsShown = true }
                                .frame(maxWidth: 260)
                                .frame(height: 44)
                                .animation(.smooth, value: model.builds.background.map(\.state))
                        }
                        .containerBackground(.clear, for: .navigation)
                        .modifier(systemColumn(visible: column))
                        .navigationDestination(for: OrbitDestination.self) { destination in
                            screen(for: destination)
                                .containerBackground(.clear, for: .navigation)
                                .modifier(systemColumn(visible: column))
                        }
                }
            }
            if !showsSidebar {
                drawer(width: min(320, size.width * 0.84))
            }
        }
        .animation(.smooth(duration: 0.3), value: drawerOpen)
    }

    @ViewBuilder private func drawer(width: CGFloat) -> some View {
        if drawerOpen {
            theme.scrim
                .ignoresSafeArea()
                .onTapGesture { setDrawer(false) }
                .transition(.opacity)
            OrbitSidebar(content: sidebarContent) { setDrawer(false) }
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .orbitSurface(.window, radius: theme.windowRadius)
                .padding(.vertical, 6)
                .padding(.leading, 6)
                .transition(.move(edge: .leading))
                .gesture(DragGesture().onEnded { value in
                    if value.translation.width < -60 { setDrawer(false) }
                })
        }
    }

    private func systemColumn(visible: Bool) -> SystemColumnToolbar {
        SystemColumnToolbar(visible: visible, canGoBack: !path.isEmpty, back: goBack, newMiniApp: { compose(nil) })
    }

    private var sidebarContent: SidebarContent {
        SidebarContent(apps: model.miniApps, synced: model.executor.isConnected,
                       statuses: [(SetupArea.executor, "Executor"), (.ai, "AI provider"), (.permissions, "Data access"), (.watch, "Watch")]
                           .map { SidebarStatus(area: $0.0, title: $0.1, status: status(of: $0.0)) },
                       current: path.last ?? .overview, version: Bundle.main.marketingVersion,
                       open: { destination in
                           setDrawer(false)
                           navigate(destination)
                       },
                       newMiniApp: {
                           setDrawer(false)
                           compose(nil)
                       })
    }

    /// The dot on the Orbit button: Executor needs a new sign-in or the AI flow has no provider.
    private var needsAttention: Bool {
        model.executor.needsSignIn || model.aiProvider == nil
    }

    private func setDrawer(_ open: Bool) {
        drawerOpen = open
    }

    private func navigate(_ destination: OrbitDestination) {
        if destination == .logs {
            logsShown = true
        } else {
            path = OrbitRoute(destination: destination).path
        }
    }

    private func goBack() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    /// An explicit build or change request opens the builder; everything else, questions, chat and commands
    /// such as "delete Sleep", goes to the chat.
    private func submitPrompt() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            compose(nil)
            return
        }
        prompt = ""
        switch PromptRouter.intent(of: text, apps: model.miniApps.map(MiniAppRef.init)) {
        case .build:
            compose(nil, instruction: text)
        case .change(let app):
            compose(model.manifest(id: app.id), instruction: text)
        case .answer, .manage, .reply:
            ask(text)
        }
    }

    /// Opens the chat, sending `question` when there is one.
    private func ask(_ question: String) {
        let session = ChatSession(apps: { model.miniApps.map(MiniAppRef.init) }, synced: { model.executor.isConnected }) {
            try model.makeChatEngine()
        }
        let log = OrbitLog(source: .app, category: "chat")
        session.actions = ChatActions(
            build: { app, instruction in
                chatComposer = makeComposer(app.flatMap { model.manifest(id: $0.id) }, instruction: instruction)
            },
            open: { app in
                chat = nil
                navigate(.miniApp(app.id))
            },
            delete: { app in try await deleteMiniApp(id: app.id) },
            log: { log.info($0) })
        chat = session
        if !question.isEmpty {
            session.send(question)
        }
    }

    @ViewBuilder private func screen(for destination: OrbitDestination) -> some View {
        switch destination {
        case .overview:
            EmptyView()
        case .apps:
            AppsScreen(apps: model.miniApps, synced: model.executor.isConnected, close: goBack, open: navigate,
                       newMiniApp: { compose(nil) }, ask: { compose(nil, instruction: $0) })
        case .settings:
            SettingsScreen(design: $design, wallpaper: $wallpaper,
                           statuses: Dictionary(uniqueKeysWithValues: SetupArea.allCases.map { ($0, status(of: $0)) }),
                           version: Bundle.main.marketingVersion, close: goBack, openLogs: { logsShown = true })
        case .logs:
            EmptyView()
        case .setup(let area):
            OrbitWindow(title: area.title, subtitle: status(of: area).text, icon: .system(area.symbol),
                        closeIsBack: path.count > 1, close: goBack) {
                detail(for: destination)
                    .scrollContentBackground(.hidden)
            }
        case .miniApp:
            detail(for: destination)
        }
    }

    @ViewBuilder private func detail(for destination: OrbitDestination) -> some View {
        switch destination {
        case .miniApp(let id):
            if let app = model.manifest(id: id) {
                MiniAppScreen(app: app, snapshot: model.actions.snapshot(model.snapshot, for: app), healthNotice: model.healthNotice(for: app),
                              source: model.executor.source(of: app.id),
                              hasConflict: model.executor.hasConflict(app.id), canSendToT3: model.executor.isConnected,
                              actions: model.actions, close: goBack) { action in
                    switch action {
                    case .showWidgets: widgetPreview = app
                    case .edit: compose(app)
                    case .delete: deleting = app
                    case .sendToT3: t3Task = T3TaskDraft(miniApp: app)
                    case .takeExecutorVersion: Task { await model.executor.resolveConflict(id: app.id, keepPhone: false) }
                    case .requestHealth: Task { await model.requestHealthAccess() }
                    case .requestHealthRecords: Task { await model.requestHealthRecordAccess() }
                    }
                }
            } else {
                OrbitWindow(title: "Not found", icon: .system("circle.hexagongrid"), close: goBack) {
                    ContentUnavailableView("This mini-app no longer exists", systemImage: "circle.hexagongrid")
                }
            }
        case .setup(.health):
            HealthScreen(state: model.health.state, status: status(of: .health), recordsRequested: model.health.recordsRequested,
                         requestAccess: { Task { await model.requestHealthAccess() } },
                         requestRecords: { Task { await model.requestHealthRecordAccess() } })
        case .setup(.widgets):
            WidgetsScreen(apps: model.miniApps) { widgetPreview = $0 }
        case .setup(.watch):
            WatchScreen(state: model.watch.state, status: status(of: .watch), leftOut: model.watch.leftOut)
        case .setup(.permissions):
            PermissionsScreen(permissions: model.permissions, changed: model.dataAccessChanged, miniApps: model.miniApps, actions: model.actions)
        case .setup(.ai):
            AIProvidersScreen(model: model)
        case .setup(.executor):
            ExecutorScreen(executor: model.executor)
        case .overview, .apps, .settings, .logs:
            EmptyView()
        }
    }

    private func status(of area: SetupArea) -> SetupStatus {
        switch area {
        case .health:
            switch model.health.state {
            case .unavailable: SetupStatus("Not available", .secondary)
            case .notRequested: SetupStatus("Allow", .orange)
            case .requested: SetupStatus("Requested", .green)
            }
        case .widgets:
            model.miniApps.contains { !$0.widgets.families.isEmpty }
                ? SetupStatus("Ready", .green)
                : SetupStatus("No widgets", .secondary)
        case .watch:
            switch model.watch.state {
            case .checking: SetupStatus("Checking", .secondary)
            case .unsupported: SetupStatus("Not available", .secondary)
            case .notPaired: SetupStatus("No watch", .secondary)
            case .appMissing: SetupStatus("Not installed", .orange)
            case .connected: SetupStatus("Connected", .green)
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
            model.executor.needsSignIn ? SetupStatus("Sign in again", .orange)
                : !model.executor.isConnected ? SetupStatus("Not connected", .secondary)
                : model.executor.lastSync.map { SetupStatus("Synced \($0.formatted(date: .omitted, time: .shortened))", .green) }
                ?? SetupStatus("Connected", .green)
        }
    }

    /// Opens the prompt sheet: empty for a new mini-app, with the manifest for an edit, or already sending
    /// an instruction from the home field, a chip or the Apps search.
    private func compose(_ original: MiniAppManifest?, instruction: String? = nil) {
        composer = makeComposer(original, instruction: instruction)
    }

    private func makeComposer(_ original: MiniAppManifest?, instruction: String?) -> MiniAppComposer {
        let composer = MiniAppComposer(original: original, existingIDs: Set(model.miniApps.map(\.id)), queue: model.builds) {
            try model.makeGenerator()
        }
        if let instruction {
            composer.instruction = instruction
            composer.submit()
        }
        return composer
    }

    private func composerSheet(_ composer: MiniAppComposer, save: @escaping (MiniAppManifest) -> Void) -> some View {
        MiniAppComposerSheet(composer: composer, provider: model.aiProvider ?? model.aiSettings.provider, snapshot: model.snapshot,
                             executor: model.executor, current: composer.original.flatMap { model.manifest(id: $0.id) },
                             save: save)
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
    }

    private func save(_ manifest: MiniAppManifest, base: MiniAppManifest?) {
        perform {
            try model.save(manifest, base: base)
            composer = nil
            navigate(.miniApp(manifest.id))
        }
    }

    private func delete(_ app: MiniAppManifest) {
        Task {
            do {
                try await deleteMiniApp(id: app.id)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// The one delete path, for the mini-app menu and the chat: store, sync tombstone and Executor.
    private func deleteMiniApp(id: String) async throws {
        try await model.delete(id: id)
        path.removeAll { $0 == .miniApp(id) }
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
        path = route.destination == .logs ? [] : route.path
        logsShown = route.destination == .logs
        drawerOpen = route.drawer
        if route.prompt {
            compose(nil)
        }
        if let question = route.ask {
            ask(question)
        }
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
