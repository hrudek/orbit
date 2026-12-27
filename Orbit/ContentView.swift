import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    @Binding var pendingURL: URL?
    let initialLaunch: Bool
    @State private var path: [OrbitDestination] = []
    @State private var drawerOpen = false
    @State private var drawerPull: CGFloat?
    @GestureState private var homeDragging = false
    @State private var swipeCancelled = false
    @State private var pullSettling = false
    @State private var drawerPush: CGFloat?
    @GestureState private var drawerPushing = false
    @State private var appCovering = false
    @State private var appScreens = 0
    @State private var sidebarPinnable = false
    @State private var prompt = ""
    @AppStorage(Appearance.wallpaperKey) private var wallpaper = WallpaperChoice.automatic
    @AppStorage("OrbitSidebarCollapsed") private var sidebarCollapsed = false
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
    @State private var pinNotice: String?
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var miniAppZoom

    private var theme: OrbitTheme {
        OrbitTheme(night: colorScheme == .dark)
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height + geometry.safeAreaInsets.bottom
            let wide = min(geometry.size.width, height) >= 560 && geometry.size.width >= 600
            let innerColumn = wide || (geometry.safeAreaInsets.trailing > 20 && geometry.size.height > geometry.size.width)
            let column = innerColumn || SystemBar.isDuo
            let pinnable = wide && geometry.size.width > height
            shell(wide: wide, pinnable: pinnable, column: column, size: geometry.size, top: geometry.safeAreaInsets.top)
                .overlay(alignment: .bottom) {
                    if !path.isEmpty, let note = pinNote {
                        pinConfirmation(note, from: .bottom)
                            .padding(.bottom, OrbitSpacing.l)
                    }
                }
                .animation(.smooth, value: pinNote?.id)
                .sensoryFeedback(.selection, trigger: pinNote?.id) { _, new in new != nil }
                .onChange(of: column, initial: true) { _, visible in hasSystemColumn = visible }
                .onChange(of: columnWidth(geometry, inner: innerColumn), initial: true) { _, width in
                    systemColumnWidth = width
                }
                .onChange(of: innerColumn, initial: true) { _, seen in if seen { SystemBar.columnSeen() } }
                .onChange(of: pinnable, initial: true) { old, new in
                    sidebarPinnable = new
                    guard old != new else { return }
                    drawerOpen = false
                    cancelSwipe()
                }
                .onChange(of: geometry.size.width) { cancelSwipe() }
                .onChange(of: homeDragging) { _, dragging in
                    guard !dragging else { return }
                    swipeCancelled = false
                    // On a normal release `onEnded` has already decided; this only catches a cancelled drag, in
                    // whichever order SwiftUI resets the gesture state and calls `onEnded`.
                    Task { @MainActor in
                        guard !homeDragging else { return }
                        settleBackIfPulled()
                    }
                }
                .onChange(of: drawerPushing) { _, pushing in
                    guard !pushing, drawerPush != nil else { return }
                    Task { @MainActor in
                        guard !drawerPushing, drawerPush != nil else { return }
                        withAnimation(motion) { drawerPush = nil }
                    }
                }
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
        .onChange(of: path) {
            if let justBuilt, !path.contains(.miniApp(justBuilt)) { self.justBuilt = nil }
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
            FleetMachineSheet(model: model.fleet, id: machine.id, home: goHome)
                .environment(\.orbitTheme, theme)
                .environment(\.orbitSystemColumn, hasSystemColumn)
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
        .alert("Dock full", isPresented: Binding { pinNotice != nil } set: { if !$0 { pinNotice = nil } }) {
            Button("OK") {}
        } message: {
            Text(pinNotice ?? "")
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

    @ViewBuilder private func shell(wide: Bool, pinnable inner: Bool, column: Bool, size: CGSize, top: CGFloat) -> some View {
        let shown = inner && !sidebarCollapsed
        let pinnable = inner && !miniAppOpen
        let pinned = pinnable && !sidebarCollapsed
        let pulled = pinnable && drawerPull != nil
        let panelWidth = theme.sidebarWidth
        let inset = shown ? panelWidth : 0
        ZStack(alignment: .leading) {
            WallpaperView(choice: wallpaper, display: WallpaperDisplay(width: size.width, height: size.height))
            NavigationStack(path: $path) {
                OrbitHome(wide: wide, apps: model.miniApps,
                          dockApps: model.pinnedApps(.dock), prompt: $prompt, promptBusy: working != nil,
                          needsAttention: needsAttention,
                          drawerOpen: (drawerOpen || drawerPull != nil) && !shown,
                          sidebarVisible: shown,
                          executorConnected: model.executor.isConnected,
                          fleet: model.fleet,
                          machineOpen: openMachine != nil,
                          actions: HomeActions(openDrawer: { openOrbit(pinnable: pinnable) }, open: navigate, launch: launch,
                                               submit: submitPrompt, connectExecutor: { navigate(.setup(.executor)) },
                                               unpinFromDock: { unpin($0, from: .dock) }, openMachine: { openMachine = $0 }))
                    .overlay(alignment: .top) {
                        Group {
                            if let session = working {
                                WorkingPill(open: {
                                    working = nil
                                    chat = session
                                })
                            } else if path.isEmpty, let note = pinNote {
                                pinConfirmation(note, from: .top)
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
                        .frame(maxWidth: 260)
                        .frame(minHeight: 44)
                        .padding(.horizontal, shown ? 0 : 72)
                        .animation(.smooth, value: model.builds.background.map(\.state))
                        .animation(.smooth, value: instantResult?.id)
                        .animation(.smooth, value: working?.id)
                        .onChange(of: working?.messages.last?.card) { _, card in
                            guard card != nil, let session = working else { return }
                            working = nil
                            show(session)
                        }
                    }
                    .padding(.leading, inset)
                    .overlay(alignment: .leading) {
                        if shown && appCovering {
                            pinnedPanel(top: top)
                        }
                    }
                    .containerBackground(.clear, for: .navigation)
                    .navigationBarTitleDisplayMode(.inline)
                    .modifier(systemColumn(visible: column))
                    .environment(\.miniAppZoom, miniAppZoom)
                    .navigationDestination(for: OrbitDestination.self) { destination in
                        Group {
                            if destination.isMiniApp {
                                screen(for: destination)
                            } else {
                                screen(for: destination)
                                    .padding(.leading, inset)
                                    .modifier(systemColumn(visible: column))
                            }
                        }
                        .containerBackground(.clear, for: .navigation)
                    }
            }
            .simultaneousGesture(edgeSwipe(width: pinnable ? panelWidth : drawerWidth(size), pinnable: pinnable),
                                 including: edgeSwipeEnabled(pinnable: pinnable) ? .all : .subviews)
            .accessibilityHidden(drawerOpen && !pinned)
            if (shown || pulled) && !appCovering {
                pinnedPanel(top: top)
                    .offset(x: pulled ? (drawerPull ?? 0) - panelWidth : 0)
                    .transition(slide)
            }
            if miniAppOpen && !drawerOpen {
                appEdge(width: drawerWidth(size))
            }
            if !pinned || drawerOpen {
                drawer(width: drawerWidth(size), pulled: pinnable ? nil : drawerPull)
            }
        }
        .animation(motion, value: drawerOpen)
        .onChange(of: pinned) { _, pinned in
            if pinned && drawerOpen { setDrawer(false) }
        }
        .onChange(of: miniAppOpen) { _, open in
            if open {
                setAppCovering(true)
            } else if appScreens == 0 {
                setAppCovering(false)
            }
        }
    }

    private func setAppCovering(_ covering: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { appCovering = covering }
    }

    private func pinnedPanel(top: CGFloat) -> some View {
        OrbitSidebar(content: sidebarContent, collapse: { setSidebarCollapsed(true) })
            .safeAreaPadding(.top, top)
            .frame(width: theme.sidebarWidth)
            .frame(maxHeight: .infinity)
            .ignoresSafeArea(.container, edges: .top)
            .background {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Rectangle().fill(theme.panelFill)
                }
                .ignoresSafeArea()
            }
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(theme.edge)
                    .frame(width: 0.75)
                    .ignoresSafeArea()
            }
            .ignoresSafeArea(.keyboard)
    }

    private var fleetVisible: Bool {
        scenePhase == .active && path.isEmpty && !homeCovered
    }

    private var miniAppOpen: Bool {
        path.last?.coversSidebar ?? false
    }

    private func appEdge(width: CGFloat) -> some View {
        Color.clear
            .frame(width: OrbitSpacing.s)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .gesture(edgeSwipe(width: width, pinnable: false))
            .accessibilityElement()
            .accessibilityLabel("Menu")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { setDrawer(true) }
    }

    private func drawerWidth(_ size: CGSize) -> CGFloat {
        min(320, size.width * 0.84)
    }

    private func edgeSwipeEnabled(pinnable: Bool) -> Bool {
        (!pinnable || sidebarCollapsed) && !drawerOpen && (path.isEmpty || path == [.apps] || path == [.settings])
            && composer == nil && widgetPreview == nil
            && agentBuild == nil && !logsShown && !offerDataAccess
    }

    private func edgeSwipe(width: CGFloat, pinnable: Bool) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($homeDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                guard !swipeCancelled, drawerPull != nil || (value.startLocation.x <= 22
                    && value.translation.width > abs(value.translation.height)) else { return }
                drawerPull = min(max(value.translation.width, 0), width)
            }
            .onEnded { value in
                guard !swipeCancelled, drawerPull != nil else { return }
                let pull = min(max(value.translation.width, 0), width)
                let flick = value.predictedEndTranslation.width - value.translation.width > 120
                if pull > width * 0.4 || (flick && pull > 0) {
                    withAnimation(motion) {
                        if pinnable {
                            sidebarCollapsed = false
                        } else {
                            drawerOpen = true
                            drawerPush = nil
                        }
                        drawerPull = nil
                    }
                } else {
                    settleBackIfPulled()
                }
            }
    }

    private func cancelSwipe() {
        drawerPull = nil
        drawerPush = nil
        swipeCancelled = homeDragging
    }

    private func settleBackIfPulled() {
        guard drawerPull != nil, !pullSettling else { return }
        pullSettling = true
        withAnimation(motion) {
            drawerPull = 0
        } completion: {
            if !homeDragging { drawerPull = nil }
            pullSettling = false
        }
    }

    @ViewBuilder private func drawer(width: CGFloat, pulled: CGFloat?) -> some View {
        if drawerOpen || pulled != nil {
            let push = drawerPush ?? 0
            let progress = pulled.map { $0 / width } ?? (1 - push / (width + 6))
            theme.scrim
                .ignoresSafeArea()
                .opacity(progress)
                .onTapGesture { setDrawer(false) }
                .transition(.opacity)
                .zIndex(1)
            OrbitSidebar(content: sidebarContent) { setDrawer(false) }
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { setDrawer(false) }
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .orbitSurface(.window, radius: theme.windowRadius)
                .padding(.vertical, 6)
                .padding(.leading, 6)
                .offset(x: pulled.map { $0 - width - 6 } ?? -push)
                .transition(slide)
                .zIndex(2)
                .gesture(drawerPushGesture(width: width))
        }
    }

    private func drawerPushGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($drawerPushing) { _, pushing, _ in pushing = true }
            .onChanged { value in
                guard drawerOpen, drawerPush != nil || -value.translation.width > abs(value.translation.height) else { return }
                drawerPush = min(max(-value.translation.width, 0), width + 6)
            }
            .onEnded { value in
                guard let push = drawerPush else { return }
                let flick = value.translation.width - value.predictedEndTranslation.width > 120
                withAnimation(motion) {
                    if push > width * 0.4 || (flick && push > 0) {
                        drawerOpen = false
                    }
                    drawerPush = nil
                }
            }
    }

    private func columnWidth(_ geometry: GeometryProxy, inner: Bool) -> CGFloat {
        guard inner else { return 0 }
        let inset = geometry.safeAreaInsets.trailing
        return SystemBar.isDuo ? max(inset, 56) : inset
    }

    private func systemColumn(visible: Bool) -> SystemColumnToolbar<EmptyView> {
        SystemColumnToolbar(visible: visible, canGoHome: !path.isEmpty, canGoBack: canGoBack, back: goBack, home: goHome)
    }

    private var sidebarContent: SidebarContent {
        SidebarContent(pinned: model.pinnedApps(.sidebar),
                       needsAttention: needsAttention,
                       current: path.last.map { $0.isInSettings ? .settings : $0 } ?? .overview,
                       open: { destination in
                           setDrawer(false)
                           navigate(destination)
                       },
                       launch: { app in
                           setDrawer(false)
                           launch(app)
                       },
                       unpin: { unpin($0, from: .sidebar) })
    }

    private var needsAttention: Bool {
        model.executor.needsSignIn || model.aiProvider == nil
    }

    private func togglePin(_ ref: PinRef, _ place: PinPlace) {
        if model.pins.isPinned(ref, to: place) {
            unpin(ref, from: place)
        } else {
            do {
                try model.pin(ref, to: place)
                notePin(ref, place, pinned: true)
            } catch {
                pinNotice = error.localizedDescription
            }
        }
    }

    private func unpin(_ ref: PinRef, from place: PinPlace) {
        model.unpin(ref, from: place)
        notePin(ref, place, pinned: false)
    }

    private func pinConfirmation(_ note: PinNote, from edge: Edge) -> some View {
        PinConfirmation(note: note, edge: edge) {
            if pinNote?.id == note.id { pinNote = nil }
        }
    }

    private func notePin(_ ref: PinRef, _ place: PinPlace, pinned: Bool) {
        guard let name = model.launcherApps.first(where: { $0.ref == ref })?.name else { return }
        pinNote = PinNote(text: place.confirmation(name, pinned: pinned), pinned: pinned)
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

    private func openOrbit(pinnable: Bool) {
        if pinnable && sidebarCollapsed {
            setSidebarCollapsed(false)
        } else {
            setDrawer(true)
        }
    }

    private func setSidebarCollapsed(_ collapsed: Bool) {
        withAnimation(motion) {
            sidebarCollapsed = collapsed
        }
    }

    private var motion: Animation {
        OrbitMotion.animation(reduceMotion: reduceMotion)
    }

    private var slide: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .leading)
    }

    private func setDrawer(_ open: Bool) {
        withAnimation(motion) {
            drawerOpen = open
            drawerPush = nil
        }
    }

    private func navigate(_ destination: OrbitDestination) {
        if destination == .logs {
            logsShown = true
        } else {
            path = OrbitRoute(destination: destination).path
        }
    }

    private var canGoBack: Bool {
        webAppWithHistory != nil || path.count >= 2
    }

    private var webAppWithHistory: String? {
        guard case .miniApp(let id) = path.last, WebAppHistory.shared.canGoBack(id) else { return nil }
        return id
    }

    private func goBack() {
        if let id = webAppWithHistory {
            WebAppHistory.shared.goBack(id)
        } else if !path.isEmpty {
            path.removeLast()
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
        setDrawer(false)
        cancelSwipe()
        path.removeAll()
    }

    private func submitPrompt() {
        guard working == nil else { return }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            compose(nil)
            return
        }
        prompt = ""
        if (try? model.makeChatEngine(fast: true))?.callsTools == true {
            ask(text)
            return
        }
        switch PromptRouter.intent(of: text, apps: model.miniApps.map(MiniAppRef.init),
                                   shortcuts: model.shortcuts.map { MiniAppRef(id: $0.id, name: $0.name) }) {
        case .build:
            compose(nil, instruction: text)
        case .change(let app):
            compose(model.manifest(id: app.id), instruction: text)
        case .answer, .manage, .reply, .shortcut:
            ask(text)
        }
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
            saveShortcut: { shortcut, place in try model.saveShortcut(shortcut, pin: place) },
            deleteShortcut: { shortcut in try model.deleteShortcut(id: shortcut.id) },
            openShortcut: { shortcut in
                chat = nil
                openShortcut(shortcut)
            },
            setPin: { ref, place, on in
                if on {
                    try model.pin(ref, to: place)
                } else {
                    model.unpin(ref, from: place)
                }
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

    @ViewBuilder private func screen(for destination: OrbitDestination) -> some View {
        switch destination {
        case .overview:
            EmptyView()
        case .apps:
            AppsScreen(apps: model.launcherApps, close: goBack, launch: launch,
                       newMiniApp: { compose(nil) }, ask: { compose(nil, instruction: $0) },
                       isPinned: { model.pins.isPinned($0, to: $1) }, togglePin: togglePin,
                       editShortcut: { shortcutEditor = ShortcutEditorRequest(shortcut: $0) },
                       deleteShortcut: { deletingShortcut = $0 })
        case .settings:
            SettingsScreen(wallpaper: $wallpaper, model: model,
                           statuses: Dictionary(uniqueKeysWithValues: SetupArea.allCases.map { ($0, status(of: $0)) }),
                           version: Bundle.main.marketingVersion, close: goBack, openLogs: { logsShown = true })
        case .logs:
            EmptyView()
        case .setup(let area):
            SettingsPageView(title: area.title, subtitle: status(of: area).text, back: goBack) {
                detail(for: destination)
                    .scrollContentBackground(.hidden)
            }
        case .aiProvider(let kind):
            SettingsPageView(title: kind.title, subtitle: AIProviderBadge(kind, model: model).text, back: goBack) {
                AIProviderScreen(kind: kind, model: model)
            }
        case .miniApp:
            detail(for: destination)
                .navigationTransition(.zoom(sourceID: destination, in: miniAppZoom))
                .onAppear { appScreens += 1 }
                .onDisappear {
                    appScreens -= 1
                    if appScreens == 0 && !miniAppOpen { setAppCovering(false) }
                }
        }
    }

    @ViewBuilder private func detail(for destination: OrbitDestination) -> some View {
        switch destination {
        case .miniApp(let id):
            if let app = model.manifest(id: id) {
                MiniAppScreen(app: app, snapshot: model.actions.snapshot(model.snapshot, for: app), healthNotice: model.healthNotice(for: app),
                              slug: model.executor.slug(of: app.id),
                              pinned: Set(PinPlace.allCases.filter { model.pins.isPinned(.miniApp(app.id), to: $0) }),
                              actions: model.actions, executor: model.executor, health: model,
                              settings: model.settings[app.id] ?? MiniAppSettings(), canEdit: !((app.isWebApp || app.isWidgetOnly) && model.aiProvider == .appleIntelligence),
                              justBuilt: justBuilt == app.id, canGoBack: canGoBack, close: goBack,
                              closeApp: { path.removeAll { $0 == .miniApp(app.id) } }, home: goHome) { action in
                    switch action {
                    case .showWidgets: widgetPreview = app
                    case .edit: compose(app)
                    case .delete: deleting = app
                    case .showVersions: versionsApp = app
                    case .requestHealth: Task { await model.requestHealthAccess() }
                    case .requestHealthRecords: Task { await model.requestHealthRecordAccess() }
                    case .togglePin(let place): togglePin(.miniApp(app.id), place)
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
        path = route.destination == .logs ? [] : route.path
        logsShown = route.destination == .logs
        openMachine = nil
        if sidebarPinnable {
            drawerOpen = false
            if route.drawer {
                sidebarCollapsed = false
            }
        } else {
            drawerOpen = route.drawer
            drawerPush = nil
        }
        if route.prompt {
            compose(nil)
        }
        if let question = route.ask {
            if working == nil {
                ask(question)
            } else {
                prompt = OrbitRoute.draft(prompt, adding: question)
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
