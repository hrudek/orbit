import SwiftUI

struct LibraryScreen: View {
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var navigator = navigator
        let items = model.launcherApps
        let index = LibraryIndex(items, filter: navigator.filter, query: navigator.query, board: model.board)
        List {
            if let activity = model.activity(arrivals: false) {
                Section {
                    ActivityRow(status: activity, model: model)
                        .listRowInsets(EdgeInsets())
                }
            }
            ForEach(index.sections) { section in
                Section {
                    ForEach(section.items) { LibraryRow(item: $0, model: model, open: open) }
                } header: {
                    if let title = section.title { Text(title) }
                }
            }
        }
        .overlay {
            if index.sections.isEmpty { empty(hasItems: !items.isEmpty) }
        }
        .navigationTitle("Library")
        .searchable(text: $navigator.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search apps and widgets")
        .onSubmit(of: .search) {
            if index.items.count == 1 { open(index.items[0], nil) }
        }
        .refreshable { await model.syncNow() }
        .toolbar {
            RootToolbar(navigator: navigator)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Show", selection: $navigator.filter) {
                        ForEach(LibraryFilter.allCases) { Text($0.title) }
                    }
                } label: {
                    Label("Filter: \(navigator.filter.title)", systemImage: navigator.filter == .all
                          ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                }
            }
        }
        .onChange(of: model.arrivals, initial: true) {
            if navigator.tab == .library { model.viewedLibrary() }
        }
        .onChange(of: navigator.tab) { _, tab in
            if tab == .library { model.viewedLibrary() }
        }
    }

    private func open(_ item: LauncherApp, _ source: String?) {
        if navigator.filter == .widgets, let app = item.miniApp {
            navigator.show(.widgets(app.id), in: .library)
        } else {
            navigator.launch(item, from: source, model: model, openURL: openURL)
        }
    }

    @ViewBuilder private func empty(hasItems: Bool) -> some View {
        let query = navigator.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            ContentUnavailableView {
                Label("No matches for “\(query)”", systemImage: "magnifyingglass")
            } actions: {
                Button("Clear Search") { navigator.query = "" }
                Button("Describe New App") {
                    navigator.ideas["", default: ""] = OrbitRoute.draft(navigator.ideas["", default: ""], adding: query)
                    navigator.add([.describe(nil)])
                }
            }
        } else if hasItems {
            ContentUnavailableView {
                Label("No \(navigator.filter.title.lowercased())", systemImage: "square.grid.2x2")
            } actions: {
                Button("Show All") { navigator.filter = .all }
            }
        } else {
            LibraryEmptyState(model: model, title: "No apps yet")
        }
    }
}

private struct LibraryRow: View {
    let item: LauncherApp
    let model: OrbitModel
    let open: (LauncherApp, String?) -> Void
    @State private var deleting = false
    @State private var failure: String?
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let source = "library:\(item.id)"
        HStack(spacing: OrbitSpacing.xs) {
            Button { open(item, source) } label: {
                HStack(spacing: OrbitSpacing.s) {
                    LauncherIcon(item: item, size: 40)
                        .orbitZoomSource(source)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .foregroundStyle(Color.primary)
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.accessibilityName), \(detail)")
            trailing
        }
        .contextMenu { ItemMenu(item: item, model: model) }
    }

    @ViewBuilder private var trailing: some View {
        switch item {
        case .miniApp(let app):
            Button("Info about \(app.name)", systemImage: "info.circle") { navigator.show(.info(app.id), in: .library) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .orbitHitTarget()
        case .shortcut(let shortcut):
            Menu("Options for \(shortcut.name)", systemImage: "ellipsis") {
                ItemMenu(item: item, model: model)
                Button("Delete Shortcut", systemImage: "trash", role: .destructive) { deleting = true }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .orbitHitTarget()
            .confirmationDialog("Delete “\(shortcut.name)”?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete Shortcut", role: .destructive) {
                    do { try model.deleteShortcut(id: shortcut.id) } catch { failure = error.localizedDescription }
                }
            } message: {
                Text("The app it opens stays installed.")
            }
            .alert("Couldn’t delete the shortcut", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
                Button("OK") {}
            } message: {
                Text(failure ?? "")
            }
        }
    }

    private var detail: String {
        guard case .miniApp(let app) = item else { return "Shortcut" }
        let summary = app.summary ?? (app.isWidgetOnly ? "Widgets" : "App")
        return model.isLocal(app.id) ? "On this iPhone · \(summary)" : summary
    }
}
