import SwiftUI

@MainActor
@Observable
final class Navigator {
    enum Tab: Hashable {
        case board, library
    }

    enum Sheet: Identifiable {
        case add, settings

        var id: Self { self }
    }

    enum Panel: Identifiable {
        case board
        case shortcut(AppShortcut?)
        case settings(MiniAppManifest), grants(MiniAppManifest), versions(MiniAppManifest), homeScreen(MiniAppManifest)
        case shareLogs(URL)
        case analyzeLogs(LogExport)

        var id: String {
            switch self {
            case .board: "board"
            case .shortcut(let shortcut): "shortcut:\(shortcut?.id ?? "")"
            case .settings(let app): "settings:\(app.id)"
            case .grants(let app): "grants:\(app.id)"
            case .versions(let app): "versions:\(app.id)"
            case .homeScreen(let app): "homeScreen:\(app.id)"
            case .shareLogs: "shareLogs"
            case .analyzeLogs: "analyzeLogs"
            }
        }

        var holdsChanges: Bool {
            switch self {
            case .board, .shortcut: true
            default: false
            }
        }
    }

    struct Running: Identifiable {
        let id: String
        var source: String?
    }

    enum Host {
        case root, runner, sheet
    }

    var tab = Tab.board
    var boardPath: [OrbitPage] = []
    var libraryPath: [OrbitPage] = []
    var runnerPath: [OrbitPage] = []
    var addPath: [OrbitPage] = []
    var settingsPath: [OrbitPage] = []
    var filter = LibraryFilter.all
    var query = ""

    var sheet: Sheet?
    var panel: Panel?
    var running: Running?
    var notice: String?

    var ideas: [String: String] = [:]
    var importText = ""
    var importError: ManifestImportError?
    var imported: MiniAppManifest?

    private struct Next {
        var closesApp = true
        let run: () -> Void
    }

    @ObservationIgnored private var next: Next?

    var front: Host {
        sheet != nil ? .sheet : running != nil ? .runner : .root
    }

    func launch(_ item: LauncherApp, from source: String? = nil, model: OrbitModel, openURL: OpenURLAction) {
        switch item {
        case .miniApp(let app) where app.isWidgetOnly:
            show(.widgets(app.id), in: tab)
        case .miniApp(let app):
            run(app.id, from: source)
        case .shortcut(let shortcut):
            guard let url = shortcut.url else { return notice = shortcut.openFailure }
            openURL(url) { accepted in
                MainActor.assumeIsolated {
                    if accepted {
                        model.updateBoard { $0.launched(item.ref) }
                    } else {
                        self.notice = shortcut.openFailure
                    }
                }
            }
        }
    }

    private func run(_ id: String, from source: String?) {
        if sheet == nil, running?.id == id { return runnerPath = [] }
        afterClosing {
            self.runnerPath = []
            self.running = Running(id: id, source: source)
        }
    }

    func open(_ app: MiniAppManifest) {
        if app.isWidgetOnly {
            show(.widgets(app.id), in: tab)
        } else {
            run(app.id, from: nil)
        }
    }

    func show(_ page: OrbitPage, in tab: Tab) {
        afterClosing {
            self.tab = tab
            switch tab {
            case .board where self.boardPath.last != page: self.boardPath.append(page)
            case .library where self.libraryPath.last != page: self.libraryPath.append(page)
            default: break
            }
        }
    }

    func showLibrary(filter: LibraryFilter = .all) {
        afterClosing {
            self.tab = .library
            self.libraryPath = []
            self.filter = filter
            self.query = ""
        }
    }

    func add(_ path: [OrbitPage] = []) {
        addPath = path
        present(.add)
    }

    func addShortcut() {
        next = Next(closesApp: false) { self.panel = .shortcut(nil) }
        sheet = nil
    }

    func settings(_ path: [OrbitPage] = []) {
        settingsPath = path
        present(.settings)
    }

    private func present(_ new: Sheet) {
        guard let sheet, sheet != new else { return sheet = new }
        next = Next(closesApp: false) { self.sheet = new }
        self.sheet = nil
    }

    func open(_ route: OrbitRoute, model: OrbitModel) {
        if let open = panel {
            next = Next { self.open(route, model: model) }
            if !open.holdsChanges { panel = nil }
            return
        }
        switch route.destination {
        case .board:
            afterClosing {
                self.tab = .board
                self.boardPath = []
            }
        case .library: showLibrary()
        case .describe(let question):
            ideas["", default: ""] = OrbitRoute.draft(ideas["", default: ""], adding: question)
            add([.describe(nil)])
        case .settings(let path): settings(path)
        case .miniApp(let id):
            if let app = model.manifest(id: id) { open(app) } else { run(id, from: nil) }
        case .widgets(let id): show(.widgets(id), in: .library)
        case .standalone: break
        }
    }

    /// SwiftUI drops a presentation that starts while another one closes, so the action waits for the dismissal.
    private func afterClosing(_ action: @escaping () -> Void) {
        guard sheet != nil || running != nil else { return action() }
        next = Next(run: action)
        if sheet != nil { sheet = nil } else { running = nil }
    }

    func sheetClosed() {
        if next?.closesApp == true, running != nil { running = nil } else { runNext() }
    }

    func showLibraryAfterPanel() {
        next = next ?? Next { self.showLibrary() }
    }

    func addAfterPanel() {
        next = next ?? Next { self.add() }
    }

    func panelClosed() {
        runNext()
    }

    func runnerClosed() {
        runnerPath = []
        runNext()
    }

    private func runNext() {
        let action = next
        next = nil
        // SwiftUI ignores a presentation set from within `onDismiss` of the same modifier.
        Task { action?.run() }
    }
}
