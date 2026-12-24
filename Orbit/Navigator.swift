import SwiftUI

/// What one window shows. Sheets and the running app are presented by whichever of them is in front.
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

    /// Editors hold unsaved changes, so links wait until they close.
    enum Editor: Identifiable {
        case board
        case shortcut(AppShortcut?)

        var id: String {
            switch self {
            case .board: "board"
            case .shortcut(let shortcut): "shortcut:\(shortcut?.id ?? "")"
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
    var editor: Editor?
    var running: Running?
    var notice: String?

    /// Unsent text by edited app; "" is the new app.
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

    // MARK: Opening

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

    /// Opens an app or its widgets from a sheet, a build or a link.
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

    /// Closes Add first, so no sheet covers another one.
    func addShortcut() {
        next = Next(closesApp: false) { self.editor = .shortcut(nil) }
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

    // MARK: Links

    func open(_ route: OrbitRoute, model: OrbitModel) {
        guard editor == nil else { return next = Next { self.open(route, model: model) } }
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

    // MARK: Presentation

    /// SwiftUI drops a presentation that starts while another one closes, so the action waits for the dismissal.
    private func afterClosing(_ action: @escaping () -> Void) {
        guard sheet != nil || running != nil else { return action() }
        next = Next(run: action)
        if sheet != nil { sheet = nil } else { running = nil }
    }

    func sheetClosed() {
        if next?.closesApp == true, running != nil { running = nil } else { runNext() }
    }

    func showLibraryAfterEditor() {
        next = next ?? Next { self.showLibrary() }
    }

    func addAfterEditor() {
        next = next ?? Next { self.add() }
    }

    func editorClosed() {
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
