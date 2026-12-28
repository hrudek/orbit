import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    @Binding var pendingURL: URL?
    let initialLaunch: Bool
    @State private var shell = OrbitShell()
    @AppStorage(Appearance.wallpaperKey) private var wallpaper = WallpaperChoice.automatic
    @State private var homeScreenApp: MiniAppManifest?
    @State private var widgetPreview: MiniAppManifest?
    @State private var composer: MiniAppComposer?
    @State private var chat: ChatSession?
    @State private var chatComposer: MiniAppComposer?
    @State private var instantResult: InstantResult?
    @State private var confirmingDelete: ChatSession?
    @State private var working: ChatSession?
    @State private var buildsShown = false
    @State private var buildsComposer: MiniAppComposer?
    @State private var agentBuild: MiniAppBuild?
    @State private var justBuilt: String?
    @State private var seenFailures: Set<UUID> = []
    @State private var deleting: MiniAppManifest?
    @State private var versionsApp: MiniAppManifest?
    @State private var openMachine: FleetMachine?
    @State private var failure: String?
    @State private var pinNote: PinNote?
    @State private var shortcutEditor: ShortcutEditorRequest?
    @State private var deletingShortcut: AppShortcut?
    @State private var launchNotice: String?
    @Environment(\.openURL) private var openURL
    @State private var offerDataAccess = false
    @State private var logsShown = false
    @State private var hasSystemColumn = false
    @State private var systemColumnWidth: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var zoom

    private var theme: OrbitTheme {
        OrbitTheme(night: colorScheme == .dark)
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height + geometry.safeAreaInsets.bottom
            let wide = min(geometry.size.width, height) >= 560 && geometry.size.width >= 600
            let innerColumn = wide || (geometry.safeAreaInsets.trailing > 20 && geometry.size.height > geometry.size.width)
            tabs(display: WallpaperDisplay(width: geometry.size.width, height: geometry.size.height))
                .overlay(alignment: .bottom) {
                    if !shell.path.isEmpty, let pinNote {
                        pinConfirmation(pinNote)
                            .padding(.bottom, OrbitSpacing.l)
                    }
                }
                .animation(.smooth, value: pinNote?.id)
                .sensoryFeedback(.selection, trigger: pinNote?.id) { _, new in new != nil }
                .onChange(of: innerColumn || SystemBar.isDuo, initial: true) { _, visible in hasSystemColumn = visible }
                .onChange(of: columnWidth(geometry, inner: innerColumn), initial: true) { _, width in
                    systemColumnWidth = width
                }
                .onChange(of: innerColumn, initial: true) { _, seen in if seen { SystemBar.columnSeen() } }
        }
        .environment(\.orbitTheme, theme)
        .environment(\.orbitSystemColumn, hasSystemColumn)
        .environment(\.orbitSystemColumnWidth, systemColumnWidth)
        .tint(theme.accent)
        .environment(\.homeScreenApp, $homeScreenApp)
        .sheet(item: $homeScreenApp) { app in
            HomeScreenSheet(app: app)
        }
        .sheet(item: $widgetPreview) { app in
            NavigationStack {
                WidgetGallery(app: app, snapshot: model.actions.snapshot(model.snapshot, for: app))
                    .toolbar {
                        Button("Done") { widgetPreview = nil }
                    }
            }
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
        }
        .sheet(item: $composer) { composer in
            composerSheet(composer) { id in
                self.composer = nil
                openBuilt(id, new: composer.original == nil)
            }
        }
        .sheet(item: $chat) { session in
            ChatSheet(session: session, provider: model.aiProvider ?? model.aiSettings.provider, composer: $chatComposer,
                      openDataAccess: {
                          chat = nil
                          navigate(.setup(.permissions))
                      }, home: goHome) { composer in
                composerSheet(composer) { id in
                    chatComposer = nil
                    chat = nil
                    openBuilt(id, new: composer.original == nil)
                }
            }
            .modifier(ExecutorApprovalAlert(executor: model.executor))
            .environment(\.orbitTheme, theme)
            .environment(\.orbitSystemColumn, hasSystemColumn)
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
                            let build = model.builds.background.first { $0.manifest?.id == id }
                            if let build { model.builds.dismiss(build) }
                            openBuilt(id, new: build?.original == nil)
                        },
                        openDataAccess: {
                            buildsShown = false
                            navigate(.setup(.permissions))
                        }) { composer in
                composerSheet(composer) { id in
                    buildsComposer = nil
                    buildsShown = false
                    openBuilt(id, new: composer.original == nil)
                }
            }
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
        }
        .sheet(isPresented: $logsShown) {
            LogsScreen(model: model, logs: .shared, home: goHome)
                .environment(\.orbitTheme, theme)
                .environment(\.orbitSystemColumn, hasSystemColumn)
                .tint(theme.accent)
        }
        .sheet(isPresented: $offerDataAccess) {
            PermissionsOnboarding(permissions: model.permissions, changed: model.dataAccessChanged) {
                DataAccessOnboarding.markOffered()
                offerDataAccess = false
            }
        }
        .sheet(item: $agentBuild) { build in
            AgentBuildSheet(build: build, queue: model.builds) { id in
                model.builds.dismiss(build)
                openBuilt(id, new: build.original == nil)
            }
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
        }
        .modifier(ExecutorApprovalAlert(executor: model.executor))
        .onChange(of: shell) {
            if let justBuilt, !shell.path.contains(.miniApp(justBuilt)) { self.justBuilt = nil }
        }
        .onChange(of: model.builds.background.filter { $0.failure != nil }.map(\.id)) { showNewFailure() }
        .onChange(of: sheetShown) { showNewFailure() }
        .modifier(DeleteConfirmationAlert(session: $confirmingDelete, confirm: confirmDelete))
        .confirmationDialog("Delete app?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible, presenting: deleting) { app in
            Button("Delete “\(app.name)”", role: .destructive) { delete(app) }
        } message: { app in
            Text(deleteMessage(for: app))
        }
        .sheet(item: $versionsApp) { app in
            AppVersionsSheet(app: app, executor: model.executor)
                .environment(\.orbitTheme, theme)
                .tint(theme.accent)
        }
        .sheet(item: $openMachine) { machine in
            FleetMachineSheet(model: model.fleet, id: machine.id)
                .navigationTransition(.zoom(sourceID: OrbitZoom.Source(tab: shell.tab, id: OrbitZoom.machine(machine.id)), in: zoom))
                .environment(\.orbitTheme, theme)
                .tint(theme.accent)
        }
        .task(id: fleetVisible ? model.executor.credentialID : nil) {
            if fleetVisible { await model.fleet.keepCurrent() }
        }
        .sheet(item: $shortcutEditor) { request in
            ShortcutEditor(original: request.shortcut, existingIDs: Set(model.shortcuts.map(\.id)),
                           searchAppIcons: model.searchAppIcons) { shortcut in
                try model.saveShortcut(shortcut)
            }
            .environment(\.orbitTheme, theme)
            .tint(theme.accent)
        }
        .confirmationDialog("Delete shortcut?", isPresented: Binding { deletingShortcut != nil } set: { if !$0 { deletingShortcut = nil } },
                            titleVisibility: .visible, presenting: deletingShortcut) { shortcut in
            Button("Delete “\(shortcut.name)”", role: .destructive) {
                perform { try model.deleteShortcut(id: shortcut.id) }
            }
        } message: { _ in
            Text("The app itself stays installed.")
        }
        .alert("Couldn’t open", isPresented: Binding { launchNotice != nil } set: { if !$0 { launchNotice = nil } }) {
            Button("OK") {}
        } message: {
            Text(launchNotice ?? "")
        }
        .alert("Error", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
        .onChange(of: pendingURL, initial: true) { _, url in
            guard let url else { return }
            pendingURL = nil
            if url.isFileURL {
                logsShown = true
                Task { await LogsModel.shared.importFiles([url]) }
            } else if let route = OrbitRoute(url: url) {
                open(route)
            }
        }
        .task {
            guard initialLaunch else { return }
            offerDataAccess = DataAccessOnboarding.isDue && !model.demoMode
            if let route = UserDefaults.standard.string(forKey: "OrbitRoute").flatMap(OrbitRoute.init(route:)) {
                open(route)
            }
            if model.demoMode {
                await ScreenshotReadiness.signal()
            }
        }
    }

    private func tabs(display: WallpaperDisplay) -> some View {
        TabView(selection: $shell.tab) {
            Tab("Library", systemImage: "square.grid.2x2.fill", value: OrbitTab.library) {
                stack(.library, display: display) {
                    LibraryScreen(model: model, machineOpen: openMachine != nil, page: pageActions, launcher: launcher,
                                  openMachine: { openMachine = $0 }, connectExecutor: { navigate(.setup(.executor)) })
                }
            }
            Tab("Widgets", systemImage: "rectangle.3.group.fill", value: OrbitTab.widgets) {
                stack(.widgets, display: display) {
                    WidgetsGalleryScreen(model: model, page: pageActions, actions: widgetActions)
                }
            }
            Tab("Apps", systemImage: "circle.hexagongrid.fill", value: OrbitTab.apps) {
                stack(.apps, display: display) {
                    AppsScreen(apps: model.launcherApps, page: pageActions, launcher: launcher)
                }
            }
            Tab(value: OrbitTab.search, role: .search) {
                stack(.search, display: display) {
                    SearchScreen(model: model, page: pageActions, launcher: launcher, widgets: widgetActions,
                                 openMachine: { openMachine = $0 }, build: { compose(nil, instruction: $0) })
                }
            }
        }
        .tabViewStyle(.tabBarOnly)
    }

    private func stack(_ tab: OrbitTab, display: WallpaperDisplay, @ViewBuilder root: () -> some View) -> some View {
        NavigationStack(path: Binding { shell.paths[tab] ?? [] } set: { shell.paths[tab] = $0 }) {
            root()
                .safeAreaInset(edge: .bottom, spacing: 0) { if shell.tab == tab { pill } }
                .containerBackground(for: .navigation) { WallpaperView(choice: wallpaper, display: display) }
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: OrbitDestination.self) { destination in
                    screen(for: destination, in: tab)
                        .containerBackground(for: .navigation) { WallpaperView(choice: wallpaper, display: display) }
                }
        }
        .environment(\.orbitZoom, OrbitZoom(namespace: zoom, tab: tab))
    }

    private var pill: some View {
        Group {
            if let session = working {
                WorkingPill(open: {
                    working = nil
                    chat = session
                })
            } else if let pinNote {
                pinConfirmation(pinNote)
            } else if let result = instantResult {
                InstantPill(result: result, open: {
                    instantResult = nil
                    chat = result.session
                }, dismiss: {
                    if instantResult?.id == result.id { instantResult = nil }
                })
            } else {
                BuildPill(queue: model.builds, open: openBuildPill)
            }
        }
        .frame(maxWidth: 320)
        .padding(.horizontal, OrbitSpacing.l)
        .padding(.vertical, OrbitSpacing.xs)
        .animation(.smooth, value: model.builds.background.map(\.state))
        .animation(.smooth, value: instantResult?.id)
        .animation(.smooth, value: working?.id)
        .onChange(of: working?.messages.last?.card) { _, card in
            guard card != nil, let session = working else { return }
            working = nil
            show(session)
        }
    }

    private var pageActions: PageActions {
        PageActions(needsAttention: model.executor.needsSignIn || model.aiProvider == nil,
                    openSettings: { navigate(.settings) }, newApp: { compose(nil) },
                    addShortcut: { shortcutEditor = ShortcutEditorRequest(shortcut: nil) }, ask: { ask("") })
    }

    private var launcher: LauncherActions {
        LauncherActions(launch: launch, isPinned: { model.pins.isPinned($0) }, togglePin: togglePin,
                        canEdit: { if case .miniApp(let app) = $0 { canEdit(app) } else { true } },
                        edit: { app in
                            switch app {
                            case .miniApp(let manifest): compose(manifest)
                            case .shortcut(let shortcut): shortcutEditor = ShortcutEditorRequest(shortcut: shortcut)
                            }
                        },
                        delete: { app in
                            switch app {
                            case .miniApp(let manifest): deleting = manifest
                            case .shortcut(let shortcut): deletingShortcut = shortcut
                            }
                        },
                        showVersions: { versionsApp = $0 }, showWidgets: { widgetPreview = $0 })
    }

    private var widgetActions: WidgetGalleryActions {
        WidgetGalleryActions(open: { app in
                                 if app.isWidgetOnly { widgetPreview = app } else { navigate(.miniApp(app.id)) }
                             },
                             canEdit: canEdit, edit: { compose($0) }, showSizes: { widgetPreview = $0 },
                             showHowTo: { navigate(.setup(.widgets)) }, delete: { deleting = $0 })
    }

    private func canEdit(_ app: MiniAppManifest) -> Bool {
        !((app.isWebApp || app.isWidgetOnly) && model.aiProvider == .appleIntelligence)
    }

    private var fleetVisible: Bool {
        scenePhase == .active && (shell.tab == .library || shell.tab == .search) && shell.path.isEmpty && !homeCovered
    }

    private func columnWidth(_ geometry: GeometryProxy, inner: Bool) -> CGFloat {
        guard inner else { return 0 }
        let inset = geometry.safeAreaInsets.trailing
        return SystemBar.isDuo ? max(inset, 56) : inset
    }

    private func systemColumn(visible: Bool) -> SystemColumnToolbar<EmptyView> {
        SystemColumnToolbar(visible: visible, canGoBack: canGoBack, back: goBack, home: goHome)
    }

    private func togglePin(_ ref: PinRef) {
        let pinned = model.pins.isPinned(ref)
        if pinned {
            model.unpin(ref)
        } else {
            do {
                try model.pin(ref)
            } catch {
                failure = error.localizedDescription
                return
            }
        }
        guard let name = model.launcherApps.first(where: { $0.ref == ref })?.name else { return }
        pinNote = PinNote(text: pinned ? "Unpinned “\(name)”" : "Pinned “\(name)” to Library", pinned: !pinned)
    }

    private func pinConfirmation(_ note: PinNote) -> some View {
        PinConfirmation(note: note) {
            if pinNote?.id == note.id { pinNote = nil }
        }
    }

    private func launch(_ app: LauncherApp) {
        switch app {
        case .miniApp(let manifest):
            navigate(.miniApp(manifest.id))
        case .shortcut(let shortcut):
            openShortcut(shortcut)
        }
    }

    private func openShortcut(_ shortcut: AppShortcut) {
        guard let url = shortcut.url else {
            launchNotice = ShortcutReplies.openFailed(shortcut)
            return
        }
        openURL(url) { accepted in
            if !accepted {
                launchNotice = ShortcutReplies.openFailed(shortcut)
            }
        }
    }

    private func navigate(_ destination: OrbitDestination) {
        if destination == .logs {
            logsShown = true
        } else {
            shell.open(destination)
        }
    }

    private var canGoBack: Bool {
        webAppWithHistory != nil || shell.canGoBack
    }

    private var webAppWithHistory: String? {
        guard case .miniApp(let id) = shell.path.last, WebAppHistory.shared.canGoBack(id) else { return nil }
        return id
    }

    private func goBack() {
        if let id = webAppWithHistory {
            WebAppHistory.shared.goBack(id)
        } else if !shell.path.isEmpty {
            shell.path.removeLast()
        }
    }

    private func goHome() {
        KeyboardState.dismiss()
        widgetPreview = nil
        composer = nil
        chatComposer = nil
        chat = nil
        working = nil
        buildsComposer = nil
        buildsShown = false
        logsShown = false
        shortcutEditor = nil
        deleting = nil
        versionsApp = nil
        openMachine = nil
        deletingShortcut = nil
        shell.goHome()
    }

    private func ask(_ question: String) {
        let session = ChatSession(apps: { model.miniApps.map(MiniAppRef.init) }, shortcuts: { model.shortcuts },
                                  synced: { model.executor.isConnected },
                                  makeFastEngine: { try model.makeChatEngine(fast: true) }) {
            try model.makeChatEngine()
        }
        let log = OrbitLog(source: .app, category: "chat")
        session.actions = ChatActions(
            build: { app, instruction in
                if let original = app.flatMap({ model.manifest(id: $0.id) }) {
                    chatComposer = makeComposer(original, instruction: instruction)
                } else if let failed = startNewBuild(instruction) {
                    chatComposer = failed
                } else {
                    chat = nil
                }
            },
            open: { app in
                chat = nil
                navigate(.miniApp(app.id))
            },
            delete: { app in try await deleteMiniApp(id: app.id) },
            log: { log.info($0) },
            saveShortcut: { shortcut in try model.saveShortcut(shortcut) },
            deleteShortcut: { shortcut in try model.deleteShortcut(id: shortcut.id) },
            openShortcut: { shortcut in
                chat = nil
                openShortcut(shortcut)
            },
            setPin: { ref, on in
                if on { try model.pin(ref) } else { model.unpin(ref) }
            },
            searchAppIcons: model.searchAppIcons)
        instantResult = nil
        guard !question.isEmpty else {
            chat = session
            return
        }
        working = nil
        if let run = session.send(question), session.routing {
            working = session
            Task {
                await run.value
                guard working === session else { return }
                working = nil
                settle(session)
            }
        } else {
            settle(session)
        }
    }

    private func settle(_ session: ChatSession) {
        if session.handedOff {
            if chatComposer != nil { chat = session }
        } else if let text = session.silentSuccess {
            instantResult = InstantResult(session: session, text: text)
        } else {
            show(session)
        }
    }

    private func show(_ session: ChatSession) {
        if session.deleteConfirmation != nil {
            confirmingDelete = session
        } else {
            chat = session
        }
    }

    private func confirmDelete(_ session: ChatSession) {
        guard let message = session.deleteConfirmation else { return }
        let run = session.confirmDelete(in: message)
        Task {
            await run?.value
            guard let last = session.messages.last, last.id != message.id else { return }
            if last.failed {
                chat = session
            } else {
                instantResult = InstantResult(session: session, text: last.text)
            }
        }
    }

    @ViewBuilder private func screen(for destination: OrbitDestination, in tab: OrbitTab) -> some View {
        switch destination {
        case .overview, .apps, .logs:
            EmptyView()
        case .settings:
            SettingsScreen(wallpaper: $wallpaper, model: model,
                           statuses: Dictionary(uniqueKeysWithValues: SetupArea.allCases.map { ($0, status(of: $0)) }),
                           version: Bundle.main.marketingVersion, close: goBack, openLogs: { logsShown = true })
                .modifier(systemColumn(visible: hasSystemColumn))
        case .setup(let area):
            SettingsPageView(title: area.title, subtitle: status(of: area).text, back: goBack) {
                detail(for: destination)
                    .scrollContentBackground(.hidden)
            }
            .modifier(systemColumn(visible: hasSystemColumn))
        case .aiProvider(let kind):
            SettingsPageView(title: kind.title, subtitle: AIProviderBadge(kind, model: model).text, back: goBack) {
                AIProviderScreen(kind: kind, model: model)
            }
            .modifier(systemColumn(visible: hasSystemColumn))
        case .miniApp(let id):
            detail(for: destination)
                .navigationTransition(.zoom(sourceID: OrbitZoom.Source(tab: tab, id: OrbitZoom.miniApp(id)), in: zoom))
                .toolbarVisibility(.hidden, for: .tabBar)
        }
    }

    @ViewBuilder private func detail(for destination: OrbitDestination) -> some View {
        switch destination {
        case .miniApp(let id):
            if let app = model.manifest(id: id) {
                MiniAppScreen(app: app, snapshot: model.actions.snapshot(model.snapshot, for: app), healthNotice: model.healthNotice(for: app),
                              slug: model.executor.slug(of: app.id),
                              pinned: model.pins.isPinned(.miniApp(app.id)),
                              actions: model.actions, executor: model.executor, health: model,
                              settings: model.settings[app.id] ?? MiniAppSettings(), canEdit: canEdit(app),
                              justBuilt: justBuilt == app.id, canGoBack: canGoBack, close: goBack,
                              closeApp: { shell.close(.miniApp(app.id)) }, home: goHome) { action in
                    switch action {
                    case .showWidgets: widgetPreview = app
                    case .edit: compose(app)
                    case .delete: deleting = app
                    case .showVersions: versionsApp = app
                    case .requestHealth: Task { await model.requestHealthAccess() }
                    case .requestHealthRecords: Task { await model.requestHealthRecordAccess() }
                    case .togglePin: togglePin(.miniApp(app.id))
                    case .saveSettings(let settings): model.saveSettings(settings, for: app.id)
                    }
                }
            } else {
                OrbitWindow(title: "Not found", icon: .system("circle.hexagongrid"), close: goBack) {
                    ContentUnavailableView {
                        Label("This app no longer exists", systemImage: "circle.hexagongrid")
                    } actions: {
                        Button("Show Apps") { navigate(.apps) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .modifier(systemColumn(visible: hasSystemColumn))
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
        case .setup(.executor):
            ExecutorScreen(executor: model.executor)
        case .setup(.ai):
            AIProvidersScreen(model: model)
        case .overview, .apps, .settings, .aiProvider, .logs:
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

    private func compose(_ original: MiniAppManifest?, instruction: String? = nil) {
        if original == nil, let instruction {
            composer = startNewBuild(instruction)
        } else {
            composer = makeComposer(original, instruction: instruction)
        }
    }

    private func startNewBuild(_ instruction: String) -> MiniAppComposer? {
        let composer = makeComposer(nil, instruction: nil)
        composer.instruction = instruction
        return composer.submitInBackground() ? nil : composer
    }

    private func openBuilt(_ id: String, new: Bool) {
        justBuilt = new ? id : nil
        navigate(.miniApp(id))
    }

    private func openBuildPill() {
        let builds = model.builds.background
        guard builds.count == 1, let build = builds.first else {
            buildsShown = true
            return
        }
        if build.state == .done, let id = build.manifest?.id {
            model.builds.dismiss(build)
            openBuilt(id, new: build.original == nil)
        } else if build.route == .agent {
            agentBuild = build
        } else if build.state == .paused {
            model.builds.resume(build)
        } else if build.failure != nil {
            showFailure(of: build)
        } else if [.queued, .writing, .validating].contains(build.state) {
            composer = MiniAppComposer(watching: build, queue: model.builds, existingIDs: Set(model.miniApps.map(\.id))) {
                try model.makeGenerator()
            }
        } else {
            buildsShown = true
        }
    }

    private var sheetShown: Bool { homeCovered || openMachine != nil }

    /// Whether a sheet hides home; the sheet of a machine shows the same report.
    private var homeCovered: Bool {
        composer != nil || chat != nil || buildsShown || widgetPreview != nil || agentBuild != nil || logsShown
            || shortcutEditor != nil || offerDataAccess || homeScreenApp != nil || versionsApp != nil
    }

    private func showNewFailure() {
        if buildsShown { seenFailures.formUnion(model.builds.background.filter { $0.failure != nil }.map(\.id)) }
        guard !sheetShown,
              let build = model.builds.background.first(where: { $0.failure != nil && !seenFailures.contains($0.id) }) else { return }
        showFailure(of: build)
    }

    private func showFailure(of build: MiniAppBuild) {
        seenFailures.insert(build.id)
        if build.route == .agent {
            agentBuild = build
            return
        }
        composer = MiniAppComposer(failed: build, queue: model.builds, existingIDs: Set(model.miniApps.map(\.id))) {
            try model.makeGenerator()
        }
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

    private func composerSheet(_ composer: MiniAppComposer, open: @escaping (String) -> Void) -> some View {
        MiniAppComposerSheet(composer: composer, provider: model.aiProvider ?? model.aiSettings.provider,
                             executor: model.executor, current: composer.original.flatMap { model.manifest(id: $0.id) },
                             open: open, home: goHome)
            .environment(\.orbitTheme, theme)
            .environment(\.orbitSystemColumn, hasSystemColumn)
            .tint(theme.accent)
    }

    private func deleteMessage(for app: MiniAppManifest) -> String {
        "“\(app.name)” is deleted permanently in Executor, with all its versions, and on this iPhone. "
            + "Widgets that show it become empty. This needs a connection to Executor."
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

    private func deleteMiniApp(id: String) async throws {
        try await model.delete(id: id)
        shell.close(.miniApp(id))
    }

    private func perform(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func open(_ route: OrbitRoute) {
        if route.destination == .logs { shell.path = [] } else { shell.open(route.destination) }
        logsShown = route.destination == .logs
        openMachine = nil
        if route.prompt {
            compose(nil)
        }
        if let question = route.ask {
            if let session = working {
                // One question at a time: the next one waits as a draft in the chat of the first.
                session.input = OrbitRoute.draft(session.input, adding: question)
                working = nil
                chat = session
            } else {
                ask(question)
            }
        }
        widgetPreview = route.widgetPreview.flatMap { model.manifest(id: $0) }
    }
}

// scripts/local-simulator.sh waits for `tmp/orbit-ready` in the data container before it takes a screenshot.
enum ScreenshotReadiness {
    static func signal() async {
        try? await Task.sleep(for: .seconds(1.2))
        let marker = FileManager.default.temporaryDirectory.appending(path: "orbit-ready")
        try? Data("ready".utf8).write(to: marker, options: .atomic)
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

private struct DeleteConfirmationAlert: ViewModifier {
    @Binding var session: ChatSession?
    let confirm: (ChatSession) -> Void

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: Binding { session != nil } set: { if !$0 { session = nil } },
                   presenting: session) { session in
                Button("Delete", role: .destructive) { confirm(session) }
                Button("Cancel", role: .cancel) {
                    if let message = session.deleteConfirmation { session.cancelCard(in: message) }
                }
            } message: { _ in
                Text(detail)
            }
    }

    private var text: String {
        session?.deleteConfirmation?.text ?? ""
    }

    private var title: String {
        guard let end = text.range(of: "?") else { return text.isEmpty ? "Delete?" : text }
        return String(text[..<end.upperBound])
    }

    private var detail: String {
        guard let end = text.range(of: "?") else { return "" }
        return text[end.upperBound...].trimmingCharacters(in: .whitespaces)
    }
}
