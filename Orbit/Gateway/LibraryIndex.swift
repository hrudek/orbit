import Foundation

enum LibraryFilter: String, CaseIterable, Identifiable, Sendable {
    case all, apps, widgets, shortcuts

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "All"
        case .apps: "Apps"
        case .widgets: "Widgets"
        case .shortcuts: "Shortcuts"
        }
    }

    func includes(_ item: LauncherApp) -> Bool {
        switch self {
        case .all: true
        case .apps: item.miniApp.map { !$0.isWidgetOnly } ?? false
        case .widgets: item.miniApp.map { !$0.widgets.families.isEmpty } ?? false
        case .shortcuts: item.miniApp == nil
        }
    }
}

struct LibraryIndex: Equatable, Sendable {
    struct Section: Identifiable, Equatable, Sendable {
        var title: String?
        var items: [LauncherApp]

        var id: String { title ?? "" }
    }

    var sections: [Section]

    var items: [LauncherApp] { sections.flatMap(\.items) }

    init(_ all: [LauncherApp], filter: LibraryFilter = .all, query: String = "", board: BoardState = BoardState()) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard filter == .all, query.isEmpty else {
            let items = all.filter { filter.includes($0) && $0.matches(query) }
            sections = items.isEmpty ? [] : [Section(items: items)]
            return
        }
        let unseen = Set(board.unseen.map(PinRef.miniApp))
        let new = all.filter { unseen.contains($0.ref) }
        let recent = board.recent.compactMap { ref in all.first { $0.ref == ref } }.filter { !unseen.contains($0.ref) }
        let earlier = Set((new + recent).map(\.ref))
        let rest = all.filter { !earlier.contains($0.ref) }
        sections = [Section(title: "New", items: new), Section(title: "Recently opened", items: recent),
                    Section(title: earlier.isEmpty ? nil : "All other items", items: rest)].filter { !$0.items.isEmpty }
    }
}
