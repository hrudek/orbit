import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    /// Home is the root; mini-apps open on top full screen, Apps, Settings and settings pages as windows.
    @State private var path: [OrbitDestination] = []
    @State private var drawerOpen = false
    /// How far the edge swipe has pulled the drawer, or the pinnable sidebar, out while the finger is down.
    @State private var drawerPull: CGFloat?
    /// A finger is dragging on home. Resets when the drag ends or is cancelled, which `onEnded` doesn't report.
    @GestureState private var homeDragging = false
    /// The display turned or folded during the edge swipe: it stays cancelled until the finger lifts.
    @State private var swipeCancelled = false
    /// The pull is sliding back out; a second slide-back would end it early.
    @State private var pullSettling = false
    /// How far the finger pushes the open drawer back in, while it is down.
    @State private var drawerPush: CGFloat?
    /// A finger is pushing the open drawer. Resets when the drag ends or is cancelled, which `onEnded` doesn't report.
    @GestureState private var drawerPushing = false
    /// A mini-app is open or still zooming back into its icon: the pinned sidebar is drawn inside home then,
    /// so the app covers it instead of the sidebar moving away.
    @State private var appCovering = false
    /// Mini-app screens on screen, counted by `onAppear` and `onDisappear`.
    @State private var appScreens = 0
    /// The sidebar can be pinned beside home: the inner display in landscape.
    @State private var sidebarPinnable = false
    @State private var prompt = ""
    @AppStorage(Appearance.wallpaperKey) private var wallpaper = WallpaperChoice.automatic
    /// The inner display's sidebar is hidden in landscape; home takes the full width.
    @AppStorage("OrbitSidebarCollapsed") private var sidebarCollapsed = false
    @State private var widgetPreview: MiniAppManifest?
    @State private var composer: MiniAppComposer?
    /// The chat behind the prompt field, and the builder it opens on top of itself.
    @State private var chat: ChatSession?
    @State private var chatComposer: MiniAppComposer?
    /// A prompt command that finished at once shows this pill instead of the chat.
    @State private var instantResult: InstantResult?
    /// A prompt that only asked to delete something: its confirmation shows as a small dialog, not the chat.
    @State private var confirmingDelete: ChatSession?
    /// The chat whose first prompt the fast model is reading: "Working …" until it settles.
    @State private var working: ChatSession?
    /// The list of background builds.
    @State private var buildsShown = false
    @State private var buildsComposer: MiniAppComposer?
    /// The status of a build T3 Code runs, from the pill.
    @State private var t3Build: MiniAppBuild?
    /// The app a build just opened: its bar offers "Discard".
    @State private var justBuilt: String?
    /// Failed background builds already shown or left in the Builds list, so each pops up once.
    @State private var seenFailures: Set<UUID> = []
    @State private var deleting: MiniAppManifest?
    /// A conflicting mini-app whose Executor version waits for confirmation before it replaces, or deletes, the phone's.
    @State private var takingExecutorVersion: MiniAppManifest?
    @State private var t3Task: T3TaskDraft?
    @State private var failure: String?
    /// Pinning to a full dock.
    @State private var pinNotice: String?
    /// The short note after a pin change.
    @State private var pinNote: PinNote?
    /// The add or edit sheet for a shortcut to another app.
    @State private var shortcutEditor: ShortcutEditorRequest?
    @State private var deletingShortcut: AppShortcut?
    /// A shortcut whose app didn't open.
    @State private var launchNotice: String?
    @Environment(\.openURL) private var openURL
    @State private var offerDataAccess = false
    /// Logs open as a sheet: the screen brings its own navigation, toolbar and search.
    @State private var logsShown = false
    /// Whether the iPhone Duo's system bar hosts the toolbar items, handed to sheets through the environment.
    @State private var hasSystemColumn = false
    /// The width of the Duo's system column at the trailing edge of the inner display, 0 elsewhere.
    @State private var systemColumnWidth: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Launcher icons on home are where mini-apps zoom out of.
    @Namespace private var miniAppZoom

    private var theme: OrbitTheme {
        OrbitTheme(night: colorScheme == .dark)
    }

    var body: some View {
        GeometryReader { geometry in
            // The inner (unfolded) display is big in both orientations (about 700 × 1000 pt); the outer display
            // and a phone, also in landscape, are not.
            // The keyboard counts as a bottom safe-area inset, so the height is measured with it: an open keyboard
            // must not turn the inner display narrow and close the sidebar.
            let height = geometry.size.height + geometry.safeAreaInsets.bottom
            let wide = min(geometry.size.width, height) >= 560 && geometry.size.width >= 600
            // The iPhone Duo's system column is a trailing inset in portrait, which other iPhones don't have.
            let innerColumn = wide || (geometry.safeAreaInsets.trailing > 20 && geometry.size.height > geometry.size.width)
            // On the Duo the system bar hosts the toolbar items on every display, as a top bar on the cover display.
            let column = innerColumn || SystemBar.isDuo
            // The sidebar is pinned beside home only on the inner display in landscape; in portrait it is
            // the drawer, as on the outer display.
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
                // On the inner display the column sits at the trailing edge; the safe area does not always report
                // it (in landscape it reads 0), so the Duo reserves at least the column's own width.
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
                    // A normal release has already settled in `onEnded`; this catches a cancelled push.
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
            // Executor's approval pauses from the chat's tool calls show on top of the chat.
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
        .sheet(item: $t3Task) { draft in
            T3TaskSheet(executor: model.executor, miniApp: draft.miniApp, instruction: "")
        }
        .sheet(item: $t3Build) { build in
            T3BuildSheet(build: build, queue: model.builds) { id in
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
        .confirmationDialog(takingExecutorVersion.map { executorDeleted($0) ? "Delete “\($0.name)” from this iPhone?" : "Use Executor version?" } ?? "",
                            isPresented: Binding { takingExecutorVersion != nil } set: { if !$0 { takingExecutorVersion = nil } },
                            titleVisibility: .visible, presenting: takingExecutorVersion) { app in
            Button(executorDeleted(app) ? "Delete from this iPhone" : "Use Executor version", role: .destructive) {
                Task { await model.executor.resolveConflict(id: app.id, keepPhone: false) }
            }
        } message: { app in
            Text(executorDeleted(app)
                 ? "Executor deleted this app. Your changes on this iPhone are lost and can’t be restored from Recently deleted."
                 : "Your changes to “\(app.name)” on this iPhone are replaced by the version in Executor.")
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
            if model.demoMode {
                await ScreenshotReadiness.signal()
            }
        }
    }

    @ViewBuilder private func shell(wide: Bool, pinnable inner: Bool, column: Bool, size: CGSize, top: CGFloat) -> some View {
        // The layout keeps the pinned sidebar while a mini-app is open, so nothing behind the app moves: the
        // app zooms over home and the panel. Over the app the edge swipe and menu open the drawer instead.
        let shown = inner && !sidebarCollapsed
        let pinnable = inner && !miniAppOpen
        let pinned = pinnable && !sidebarCollapsed
        // The edge swipe pulls the pinned sidebar itself out; on release it stays pinned or slides back.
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
                          actions: HomeActions(openDrawer: { openOrbit(pinnable: pinnable) }, open: navigate, launch: launch,
                                               newMiniApp: { compose(nil) },
                                               submit: submitPrompt, connectExecutor: { navigate(.setup(.executor)) },
                                               unpinFromDock: { unpin($0, from: .dock) }))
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
                        // The menu button sits in the top-leading corner; the pill stays centered between equal margins.
                        .padding(.horizontal, shown ? 0 : 72)
                        .animation(.smooth, value: model.builds.background.map(\.state))
                        .animation(.smooth, value: instantResult?.id)
                        .animation(.smooth, value: working?.id)
                        // A confirmation or a choice while the fast model works: the chat shows it.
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
                    // Inline like a mini-app's bar, so the navigation bar keeps one height across pushes.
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
            // The zoom out of the icon starts over the panel where it is; it moves back on top only once the app
            // has zoomed back in, from `onDisappear` of the app.
            if open {
                setAppCovering(true)
            } else if appScreens == 0 {
                // The app never got on screen, so no `onDisappear` will move the panel back.
                setAppCovering(false)
            }
        }
    }

    /// Moves the pinned sidebar between the top of the window and inside home, where an open mini-app
    /// covers it. Both sit in the same place (see `pinnedPanel(top:)`), so the swap is instant.
    private func setAppCovering(_ covering: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { appCovering = covering }
    }

    /// The sidebar flush with the top, bottom and leading edges, frosted over the wallpaper; the rows stay inside
    /// the safe area. The keyboard slides over it instead of squeezing it.
    /// `top` is the window's own top inset. Inside home the safe area also holds the navigation bar, which on the
    /// iPhone Duo is visible (its items go to the system column) and would push the rows down; the panel there
    /// moved back up after a mini-app closed. With the window's inset the rows sit in the same place in both.
    private func pinnedPanel(top: CGFloat) -> some View {
        OrbitSidebar(content: sidebarContent, collapse: { setSidebarCollapsed(true) })
            .safeAreaPadding(.top, top)
            .frame(width: theme.sidebarWidth)
            .frame(maxHeight: .infinity)
            .ignoresSafeArea(.container, edges: .top)
            .background {
                Color.clear
                    .orbitSurface(.panel, in: Rectangle())
                    .ignoresSafeArea()
            }
            .ignoresSafeArea(.keyboard)
    }

    /// A mini-app is on screen, full screen over home and the sidebar.
    private var miniAppOpen: Bool {
        path.last?.coversSidebar ?? false
    }

    /// A thin strip along the left edge over a full-screen mini-app: its swipe pulls the drawer out. It takes the
    /// touches there, so the app's own content, a web view included, never sees the swipe and keeps all of its
    /// gestures everywhere else. Kept narrow, since taps on it never reach the app. VoiceOver offers it as the
    /// menu button.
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

    /// The swipe from the left edge works on home, Apps and the Settings list only: not in a pushed window, where the
    /// system swipes back, not under a sheet, and in landscape on the inner display only while the sidebar is collapsed.
    private func edgeSwipeEnabled(pinnable: Bool) -> Bool {
        (!pinnable || sidebarCollapsed) && !drawerOpen && (path.isEmpty || path == [.apps] || path == [.settings])
            && composer == nil && widgetPreview == nil
            && t3Task == nil && t3Build == nil && !logsShown && !offerDataAccess
    }

    /// Pulls the drawer, or in landscape on the inner display the pinned sidebar, out with the finger from
    /// the left edge; it opens past 40 % or on a quick flick, else slides back.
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

    /// The display turned or folded: a swipe in progress stops until the finger lifts.
    private func cancelSwipe() {
        drawerPull = nil
        drawerPush = nil
        swipeCancelled = homeDragging
    }

    /// Slides a pulled drawer or sidebar back out: the swipe stopped short, or the drag was cancelled.
    private func settleBackIfPulled() {
        guard drawerPull != nil, !pullSettling else { return }
        pullSettling = true
        withAnimation(motion) {
            drawerPull = 0
        } completion: {
            // A new swipe that began while sliding back keeps its pull.
            if !homeDragging { drawerPull = nil }
            pullSettling = false
        }
    }

    /// `pulled` is how far the edge swipe has pulled the drawer out, while the finger is down. Scrim and drawer
    /// carry a z-index: a view leaving a ZStack otherwise drops behind its siblings and seems to vanish instead of
    /// sliding out.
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

    /// Pushes the open drawer back in with the finger: it follows to the left and on release closes past 40 % or
    /// on a quick flick, else slides back open.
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

    /// The trailing width the Duo's system column takes: on the inner display at least the column itself, elsewhere
    /// nothing (on the cover display the system bar is a top bar).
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

    /// The dot on the menu button: Executor needs a new sign-in or the AI flow has no provider.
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

    /// Home shows it in the status pill's place; windows and mini-apps at the bottom, clear of their header and the
    /// Duo's top system bar.
    private func pinConfirmation(_ note: PinNote, from edge: Edge) -> some View {
        PinConfirmation(note: note, edge: edge) {
            if pinNote?.id == note.id { pinNote = nil }
        }
    }

    private func notePin(_ ref: PinRef, _ place: PinPlace, pinned: Bool) {
        guard let name = model.launcherApps.first(where: { $0.ref == ref })?.name else { return }
        pinNote = PinNote(text: place.confirmation(name, pinned: pinned), pinned: pinned)
    }

    /// A mini-app opens full screen; a shortcut opens its app, or says why it couldn't.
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

    /// The menu button: the drawer, or in landscape on the inner display the collapsed sidebar.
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

    /// Drawer and sidebar movement; a short fade with Reduce Motion.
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

    /// Back only when it differs from Home: a step back inside a web app, or a pop that leaves a window open.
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

    /// Back to home from anywhere: closes a full-screen mini-app and every window, the sheets, dialogs, the
    /// drawer and the keyboard. Only the data-access onboarding stays, so it still gets its answer.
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
        t3Task = nil
        shortcutEditor = nil
        deleting = nil
        takingExecutorVersion = nil
        deletingShortcut = nil
        setDrawer(false)
        cancelSwipe()
        path.removeAll()
    }

    /// With a provider whose models call tools, the fast model reads every prompt. Without one, an explicit build
    /// or change request opens the builder; everything else, questions, chat and commands such as
    /// "delete Sleep", goes to the chat.
    private func submitPrompt() {
        // One prompt at a time: the next draft stays in the field until the working one settles.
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
        case .build where !namesDeletedApp(text):
            compose(nil, instruction: text)
        case .build:
            // Named like a deleted app: the chat offers to restore it first.
            ask(text)
        case .change(let app):
            compose(model.manifest(id: app.id), instruction: text)
        case .answer, .manage, .reply, .shortcut:
            ask(text)
        }
    }

    /// The prompt contains the full name of an app deleted on this phone.
    private func namesDeletedApp(_ text: String) -> Bool {
        let words = PromptWords(text)
        return model.deletedApps.contains { entry in
            let name = PromptWords(entry.manifest.name).all
            return !name.isEmpty && words.phraseIndex(name.joined(separator: " ")) != nil
        }
    }

    /// Opens the chat, sending `question` when there is one.
    private func ask(_ question: String) {
        let session = ChatSession(apps: { model.miniApps.map(MiniAppRef.init) }, shortcuts: { model.shortcuts },
                                  deleted: { model.deletedApps.map { MiniAppRef(id: $0.id, name: $0.manifest.name) } },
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
            restore: { app in
                guard let entry = model.deletedApps.first(where: { $0.id == app.id }) else { return }
                try await model.restoreDeleted(entry)
            },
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

    /// A command that finished, without anything to read, confirm or choose, shows a pill instead of the chat. A
    /// build went to the builder: the chat opens only under a builder that could not start.
    private func settle(_ session: ChatSession) {
        if session.handedOff {
            if chatComposer != nil { chat = session }
        } else if let text = session.silentSuccess {
            instantResult = InstantResult(session: session, text: text)
        } else {
            show(session)
        }
    }

    /// Opens the chat, or only the small delete dialog when deleting is all the prompt asked for.
    private func show(_ session: ChatSession) {
        if session.deleteConfirmation != nil {
            confirmingDelete = session
        } else {
            chat = session
        }
    }

    /// Delete in the small dialog: the result shows as the pill, a failure in the chat.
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
                              source: model.executor.source(of: app.id),
                              hasConflict: model.executor.hasConflict(app.id), canSendToT3: model.executor.isConnected,
                              pinned: Set(PinPlace.allCases.filter { model.pins.isPinned(.miniApp(app.id), to: $0) }),
                              history: model.history(of: app.id),
                              actions: model.actions, executor: model.executor, health: model, canEdit: !((app.isWebApp || app.isWidgetOnly) && model.aiProvider == .appleIntelligence),
                              executorDeleted: executorDeleted(app),
                              justBuilt: justBuilt == app.id, canGoBack: canGoBack, close: goBack,
                              closeApp: { path.removeAll { $0 == .miniApp(app.id) } }, home: goHome) { action in
                    switch action {
                    case .showWidgets: widgetPreview = app
                    case .edit: compose(app)
                    case .delete: deleting = app
                    case .sendToT3: t3Task = T3TaskDraft(miniApp: app)
                    case .takeExecutorVersion: takingExecutorVersion = app
                    case .requestHealth: Task { await model.requestHealthAccess() }
                    case .requestHealthRecords: Task { await model.requestHealthRecordAccess() }
                    case .togglePin(let place): togglePin(.miniApp(app.id), place)
                    case .restore(let entry): perform { try model.restore(entry) }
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

    /// Opens the prompt sheet: empty for a new mini-app, with the manifest for an edit, or already sending
    /// an instruction from the home field or the Apps search.
    private func compose(_ original: MiniAppManifest?, instruction: String? = nil) {
        if original == nil, let instruction {
            composer = startNewBuild(instruction)
        } else {
            composer = makeComposer(original, instruction: instruction)
        }
    }

    /// Builds a new app behind the home pill, without a sheet. Returns the composer with the error when it could not start.
    private func startNewBuild(_ instruction: String) -> MiniAppComposer? {
        let composer = makeComposer(nil, instruction: nil)
        composer.instruction = instruction
        return composer.submitInBackground() ? nil : composer
    }

    /// A build saved the app: open it full screen, a new one with "Discard" in its bar.
    private func openBuilt(_ id: String, new: Bool) {
        justBuilt = new ? id : nil
        navigate(.miniApp(id))
    }

    /// One background build: open the finished app, show why it failed, or watch it build. Several: the list.
    private func openBuildPill() {
        let builds = model.builds.background
        guard builds.count == 1, let build = builds.first else {
            buildsShown = true
            return
        }
        if build.state == .done, let id = build.manifest?.id {
            model.builds.dismiss(build)
            openBuilt(id, new: build.original == nil)
        } else if build.route == .t3 {
            t3Build = build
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

    private var sheetShown: Bool {
        composer != nil || chat != nil || buildsShown || widgetPreview != nil || t3Task != nil || t3Build != nil || logsShown
            || shortcutEditor != nil || offerDataAccess
    }

    /// A background build failed: its sheet opens once no other sheet is up, so the problem never hides behind the pill.
    private func showNewFailure() {
        if buildsShown { seenFailures.formUnion(model.builds.background.filter { $0.failure != nil }.map(\.id)) }
        guard !sheetShown,
              let build = model.builds.background.first(where: { $0.failure != nil && !seenFailures.contains($0.id) }) else { return }
        showFailure(of: build)
    }

    private func showFailure(of build: MiniAppBuild) {
        seenFailures.insert(build.id)
        if build.route == .t3 {
            t3Build = build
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

    /// Where the deletion goes: this phone only, or Executor too once it syncs.
    private func deleteMessage(for app: MiniAppManifest) -> String {
        let restore = "Widgets that show it become empty. You can restore it under Settings › Recently deleted."
        let executor = model.executor
        let reach: String
        if executor.source(of: app.id) == nil {
            reach = "It is deleted on this iPhone only."
        } else if executor.hasConflict(app.id) {
            reach = "It has an unresolved Executor conflict, so Executor keeps its version until the conflict is resolved."
        } else if executor.publishMiniApps {
            reach = "It will also be removed from Executor on the next sync."
        } else {
            reach = "Saving to Executor is off: Executor keeps its copy until the next sync after you turn saving back on. If the app changes in Executor first, Orbit asks which version to keep."
        }
        return reach + " " + restore
    }

    /// Executor's side of the conflict is a deletion.
    private func executorDeleted(_ app: MiniAppManifest) -> Bool {
        guard let conflict = model.executor.syncState.apps[app.id]?.conflict else { return false }
        return conflict.manifest == nil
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
        path = route.destination == .logs ? [] : route.path
        logsShown = route.destination == .logs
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

/// Tells the simulator script (`.github/orbit/simulator.sh`) that a demo launch has opened its route, so it can
/// screenshot without a fixed wait: `tmp/orbit-ready` in the app's data container, written once the
/// push, drawer or sheet animation is over.
enum ScreenshotReadiness {
    static func signal() async {
        try? await Task.sleep(for: .seconds(1.2))
        let marker = FileManager.default.temporaryDirectory.appending(path: "orbit-ready")
        try? Data("ready".utf8).write(to: marker, options: .atomic)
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

/// A prompt that only asked to delete an app or a shortcut: its confirmation as a small alert instead of the chat.
/// The question ("Delete “Sleep”?") is the title, the rest of the confirmation the message.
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
