import SwiftUI

struct BoardEditor: View {
    let model: OrbitModel
    @State private var original: BoardState
    @State private var draft: BoardState
    @State private var path: [Choice] = []
    @State private var confirmingReset = false
    @State private var confirmingAdd = false
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss

    private enum Choice {
        case favorites, widgets
    }

    init(model: OrbitModel) {
        self.model = model
        _original = State(initialValue: model.board)
        _draft = State(initialValue: model.board)
    }

    private var items: [LauncherApp] { model.launcherApps }
    private var favorites: [LauncherApp] { draft.favorites.compactMap { ref in items.first { $0.ref == ref } } }
    private var tiles: [BoardContent.Tile] { BoardContent(draft, items: items).tiles }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                favoritesSection
                widgetsSection
                if !draft.automatic {
                    Section {
                        Button("Use Automatic Layout", systemImage: "arrow.counterclockwise") { confirmingReset = true }
                            .confirmationDialog("Use automatic layout?", isPresented: $confirmingReset, titleVisibility: .visible) {
                                Button("Replace Widgets") { withAnimation { draft.useAutomaticLayout(for: model.miniApps) } }
                            } message: {
                                Text("Orbit picks the widgets and their sizes again. Your favorites stay.")
                            }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit Board")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Choice.self) { choice in
                switch choice {
                case .favorites: favoriteChoices
                case .widgets: widgetChoices
                }
            }
            .toolbar {
                CancelEditing(dirty: draft != original)
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        original = draft
                        model.updateBoard { $0.apply(draft, items: items) }
                        dismiss()
                    }
                }
                .visibilityPriority(.high)
            }
        }
        .confirmsDiscarding(draft != original) { draft = original }
    }

    private var favoritesSection: some View {
        Section {
            ForEach(favorites) { item in
                HStack(spacing: OrbitSpacing.s) {
                    LauncherIcon(item: item, size: 32)
                    Text(item.name)
                }
            }
            .onMove { from, to in
                var order = favorites.map(\.ref)
                order.move(fromOffsets: from, toOffset: to)
                draft.favorites = order + draft.favorites.filter { !order.contains($0) }
            }
            .onDelete { offsets in
                let removed = offsets.map { favorites[$0].ref }
                draft.favorites.removeAll(where: removed.contains)
            }
            Button("Choose Favorites", systemImage: "plus") { path.append(.favorites) }
        } header: {
            Text("Favorites")
        } footer: {
            if favorites.isEmpty, draft.automatic {
                Text("Without favorites, the Board shows Quick access.")
            }
        }
    }

    private var widgetsSection: some View {
        Section {
            ForEach(tiles) { tile in
                HStack(spacing: OrbitSpacing.s) {
                    LauncherIcon(item: .miniApp(tile.app), size: 32)
                    Text(tile.app.name)
                    Spacer(minLength: OrbitSpacing.xs)
                    Picker("Size of \(tile.app.name)", selection: Binding { tile.family } set: { draft.setTile(tile.id, family: $0) }) {
                        ForEach(tile.app.boardFamilies, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .onMove { from, to in
                var order = tiles.map { BoardTile(appID: $0.id, family: $0.family) }
                order.move(fromOffsets: from, toOffset: to)
                draft.tiles = order + draft.tiles.filter { tile in !order.contains { $0.appID == tile.appID } }
                draft.automatic = false
            }
            .onDelete { offsets in
                for id in offsets.map({ tiles[$0].id }) { draft.setTile(id, family: nil) }
            }
            if model.miniApps.contains(where: { !$0.boardFamilies.isEmpty }) {
                Button("Choose Widgets", systemImage: "plus") { path.append(.widgets) }
            } else {
                Text("Your apps don’t include Board widgets yet.")
                    .foregroundStyle(.secondary)
                Button("Add App", systemImage: "plus") {
                    if draft != original { confirmingAdd = true } else { addApp() }
                }
                .asksToDiscard(isPresented: $confirmingAdd, discard: addApp)
            }
        } header: {
            Text("Widgets")
        }
    }

    private func addApp() {
        navigator.addAfterPanel()
        dismiss()
    }

    private var favoriteChoices: some View {
        List(items.filter { !$0.isWidgetOnly }) { item in
            let on = draft.favorites.contains(item.ref)
            ChoiceRow(item: item, detail: nil, on: on) { draft.setFavorite(item.ref, !on) }
        }
        .navigationTitle("Choose Favorites")
    }

    private var widgetChoices: some View {
        List(items.filter { !($0.miniApp?.boardFamilies.isEmpty ?? true) }) { item in
            if let app = item.miniApp {
                let on = draft.tiles.contains { $0.appID == app.id }
                ChoiceRow(item: item, detail: app.boardFamilies.map(\.title).formatted(.list(type: .and, width: .narrow)), on: on) {
                    draft.setTile(app.id, family: on ? nil : app.boardFamily(first: draft.tiles.isEmpty))
                }
            }
        }
        .navigationTitle("Choose Widgets")
    }
}

private struct ChoiceRow: View {
    let item: LauncherApp
    let detail: String?
    let on: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: OrbitSpacing.s) {
                LauncherIcon(item: item, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Color.orbitInk : Color.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct CancelEditing: ToolbarContent {
    let dirty: Bool
    @State private var asking = false
    @Environment(\.dismiss) private var dismiss

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(role: .cancel) {
                if dirty { asking = true } else { dismiss() }
            }
            .asksToDiscard(isPresented: $asking) { dismiss() }
        }
    }
}

extension View {
    func asksToDiscard(isPresented: Binding<Bool>, discard: @escaping () -> Void) -> some View {
        confirmationDialog("Discard your changes?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive, action: discard)
        }
    }

    /// SwiftUI shows this dialog only for a swipe, not for `dismiss()`; `CancelEditing` covers the button.
    func confirmsDiscarding(_ dirty: Bool, discard: @escaping () -> Void) -> some View {
        dismissalConfirmationDialog("Discard your changes?", shouldPresent: dirty) {
            Button("Discard Changes", role: .destructive, action: discard)
        }
    }
}
