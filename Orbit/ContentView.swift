import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    @Binding var pendingURL: URL?
    let initialLaunch: Bool
    @State private var navigator = Navigator()
    @Namespace private var zoom

    var body: some View {
        TabView(selection: $navigator.tab) {
            Tab("Board", systemImage: "rectangle.3.group", value: Navigator.Tab.board) {
                NavigationStack(path: $navigator.boardPath) {
                    BoardScreen(model: model)
                        .orbitPages(model)
                }
            }
            Tab("Library", systemImage: "square.grid.2x2", value: Navigator.Tab.library) {
                NavigationStack(path: $navigator.libraryPath) {
                    LibraryScreen(model: model)
                        .orbitPages(model)
                }
            }
        }
        .modifier(SheetHost(host: .root, model: model))
        .fullScreenCover(item: $navigator.running, onDismiss: navigator.runnerClosed) { running in
            AppRunner(id: running.id, model: model)
                .modifier(SheetHost(host: .runner, model: model))
                .modifier(ZoomTransition(source: running.source))
        }
        .environment(navigator)
        .environment(\.orbitZoom, zoom)
        .tint(.orbitInk)
        .onChange(of: pendingURL, initial: true) { _, url in
            guard let url else { return }
            pendingURL = nil
            if url.isFileURL {
                navigator.open(OrbitRoute(destination: .settings([.logs])), model: model)
                Task { await LogsModel.shared.importFiles([url]) }
            } else if let route = OrbitRoute(url: url) {
                navigator.open(route, model: model)
            }
        }
        .task {
            guard initialLaunch else { return }
            if let route = UserDefaults.standard.string(forKey: "OrbitRoute").flatMap(OrbitRoute.init(route:)) {
                navigator.open(route, model: model)
            }
            if model.demoMode {
                await ScreenshotReadiness.signal()
            }
        }
    }
}

private struct SheetHost: ViewModifier {
    let host: Navigator.Host
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator

    func body(content: Content) -> some View {
        let sheet = Binding {
            host == .runner || navigator.running == nil ? navigator.sheet : nil
        } set: {
            navigator.sheet = $0
        }
        content
            .modifier(FrontHost(host: host, model: model))
            .sheet(item: sheet, onDismiss: navigator.sheetClosed) { sheet in
                SheetContent(sheet: sheet, model: model)
                    .modifier(FrontHost(host: .sheet, model: model))
            }
    }
}

private struct FrontHost: ViewModifier {
    let host: Navigator.Host
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator
    @Environment(\.orbitCovered) private var covered

    func body(content: Content) -> some View {
        let front = navigator.front == host
        content
            .modifier(ExecutorApprovalAlert(executor: model.executor, active: front && !covered && navigator.panel == nil && !model.actions.isAsking))
            .alert("Couldn’t open", isPresented: Binding { front && navigator.notice != nil } set: { if !$0 { navigator.notice = nil } }) {
                Button("OK") {}
            } message: {
                Text(navigator.notice ?? "")
            }
            .sheet(item: Binding { front ? navigator.panel : nil } set: { navigator.panel = $0 }, onDismiss: navigator.panelClosed) { panel in
                Group {
                    switch panel {
                    case .board:
                        BoardEditor(model: model)
                    case .shortcut(let shortcut):
                        ShortcutEditor(original: shortcut, existingIDs: Set(model.shortcuts.map(\.id)),
                                       searchAppIcons: model.searchAppIcons) { saved in
                            try model.saveShortcut(saved)
                            if shortcut == nil { navigator.showLibraryAfterPanel() }
                        }
                    case .settings(let app):
                        MiniAppSettingsSheet(app: app, settings: model.settings[app.id] ?? MiniAppSettings()) { model.saveSettings($0, for: app.id) }
                    case .grants(let app): MiniAppGrantsSheet(app: app, runner: model.actions)
                    case .versions(let app): AppVersionsSheet(app: app, executor: model.executor)
                    case .homeScreen(let app): HomeScreenSheet(app: app)
                    case .shareLogs(let file): ShareSheet(url: file)
                    case .analyzeLogs(let export): LogAnalysisSheet(model: model, export: export)
                    }
                }
                .modifier(ExecutorApprovalAlert(executor: model.executor, active: !covered))
            }
    }
}

private struct SheetContent: View {
    let sheet: Navigator.Sheet
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator

    var body: some View {
        @Bindable var navigator = navigator
        switch sheet {
        case .add:
            NavigationStack(path: $navigator.addPath) {
                AddScreen(model: model)
                    .orbitPages(model)
            }
        case .settings:
            NavigationStack(path: $navigator.settingsPath) {
                SettingsScreen(model: model)
                    .orbitPages(model)
            }
        }
    }
}

extension View {
    func orbitPages(_ model: OrbitModel) -> some View {
        navigationDestination(for: OrbitPage.self) { page in
            Group {
                switch page {
                case .info(let id): AppInfoScreen(id: id, model: model)
                case .widgets(let id): WidgetsPage(id: id, model: model)
                case .describe(let id): DescribeScreen(target: id, model: model)
                case .brief(let id): BriefScreen(target: id, model: model)
                case .importFile: ImportScreen()
                case .importReview: ImportReviewScreen(model: model)
                case .builds: BuildsScreen(model: model)
                case .build(let id): BuildScreen(id: id, model: model)
                case .setup(let area): SetupPage(area: area, model: model)
                case .aiProvider(let kind): AIProviderScreen(kind: kind, model: model)
                case .logs: LogsScreen(model: model, logs: .shared)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    func orbitZoomSource(_ id: String) -> some View {
        modifier(ZoomSource(id: id))
    }
}

extension EnvironmentValues {
    @Entry var orbitZoom: Namespace.ID? = nil
}

private struct ZoomSource: ViewModifier {
    let id: String
    @Environment(\.orbitZoom) private var zoom

    func body(content: Content) -> some View {
        if let zoom { content.matchedTransitionSource(id: id, in: zoom) } else { content }
    }
}

private struct ZoomTransition: ViewModifier {
    let source: String?
    @Environment(\.orbitZoom) private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let source, let zoom, !reduceMotion {
            content.navigationTransition(.zoom(sourceID: source, in: zoom))
        } else {
            content
        }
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

extension Bundle {
    var marketingVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
