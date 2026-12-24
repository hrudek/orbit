import SwiftUI
import WidgetKit

struct BoardScreen: View {
    let model: OrbitModel
    @State private var width: CGFloat = 0
    @State private var tapFailure: String?
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var items: [LauncherApp] { model.launcherApps }

    var body: some View {
        let content = BoardContent(model.board, items: items)
        let layout = BoardLayout(width: width, accessibility: typeSize.isAccessibilitySize)
        ScrollView {
            VStack(alignment: .leading, spacing: OrbitSpacing.xl) {
                if let activity = model.activity(arrivals: true) {
                    ActivityRow(status: activity, model: model)
                        .frame(maxWidth: layout.width)
                        .padding(.horizontal, BoardLayout.margin)
                }
                if content.isEmpty {
                    BoardEmptyState(model: model, items: items)
                        .frame(maxWidth: .infinity)
                } else {
                    if !content.launch.isEmpty {
                        LaunchStrip(items: content.launch, favorites: content.launchesFavorites, model: model, layout: layout)
                    }
                    if !content.tiles.isEmpty {
                        tiles(content.tiles, layout: layout)
                            .padding(.leading, BoardLayout.margin)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, OrbitSpacing.xs)
            .padding(.bottom, OrbitSpacing.xl)
            .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: model.board)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Color.orbitCanvas.ignoresSafeArea())
        .refreshable { await model.syncNow() }
        .navigationTitle("Board")
        .toolbar {
            RootToolbar(navigator: navigator)
            if !content.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit Board", systemImage: "slider.horizontal.3") { navigator.panel = .board }
                }
            }
        }
        .alert("Couldn’t complete that", isPresented: Binding { tapFailure != nil } set: { if !$0 { tapFailure = nil } }) {
            Button("OK") {}
        } message: {
            Text(tapFailure ?? "")
        }
    }

    private func tiles(_ tiles: [BoardContent.Tile], layout: BoardLayout) -> some View {
        TimelineView(.everyMinute) { timeline in
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.module), spacing: OrbitSpacing.m, alignment: .top),
                                     count: layout.columns),
                      alignment: .leading, spacing: OrbitSpacing.xs) {
                ForEach(BoardContent.rows(tiles, single: layout.single), id: \.first?.id) { row in
                    HStack(alignment: .top, spacing: BoardLayout.gap) {
                        ForEach(row) { tile in
                            BoardTileView(tile: tile, model: model, date: timeline.date, size: layout.size(of: tile.family),
                                          captionWidth: layout.accessibility ? layout.module : nil, tapped: tapped)
                        }
                        if row.count == 1, row[0].family == .systemSmall, !layout.single { Spacer(minLength: 0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(width: layout.width)
        }
    }

    private func tapped(_ tap: MiniAppTap) {
        guard !model.demoMode else { return }
        switch tap {
        case .open(let url):
            openURL(url) { accepted in
                if !accepted { MainActor.assumeIsolated { tapFailure = "No app on this iPhone opens \(url.absoluteString)." } }
            }
        case .completeReminder(let id, let due, let completed):
            Task {
                do {
                    try await ReminderToggle.shared.tap(id: id, due: due, completed: completed)
                    await model.systemData.refreshReminders()
                    WidgetCenter.shared.reloadAllTimelines()
                } catch {
                    tapFailure = error.localizedDescription
                }
            }
        }
    }
}

struct RootToolbar: ToolbarContent {
    let navigator: Navigator

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "gearshape") { navigator.settings() }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add App or Widget", systemImage: "plus") { navigator.add() }
        }
        .visibilityPriority(.high)
    }
}

private struct LaunchStrip: View {
    let items: [LauncherApp]
    let favorites: Bool
    let model: OrbitModel
    let layout: BoardLayout
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL

    var body: some View {
        if layout.accessibility {
            VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
                ForEach(items) { item in
                    button(item) {
                        HStack(spacing: OrbitSpacing.s) {
                            LauncherIcon(item: item, size: 48)
                            Text(item.name).font(.headline)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .frame(width: layout.width)
            .padding(.leading, BoardLayout.margin)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: OrbitSpacing.xs) {
                    ForEach(items) { item in
                        button(item) {
                            VStack(spacing: 6) {
                                LauncherIcon(item: item, size: 48)
                                Text(item.name)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(width: 72)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .contentMargins(.horizontal, BoardLayout.margin - OrbitSpacing.s, for: .scrollContent)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
    }

    private var title: String { favorites ? "Favorites" : "Quick access" }

    private func button(_ item: LauncherApp, @ViewBuilder label: () -> some View) -> some View {
        let source = "strip:\(item.id)"
        return Button { navigator.launch(item, from: source, model: model, openURL: openURL) } label: {
            label().contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.orbitInk)
        .accessibilityLabel(item.accessibilityName)
        .contextMenu { ItemMenu(item: item, model: model) }
        .orbitZoomSource(source)
    }
}

struct ItemMenu: View {
    let item: LauncherApp
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator

    var body: some View {
        switch item {
        case .miniApp(let app):
            Button("App Info", systemImage: "info.circle") { navigator.show(.info(app.id), in: navigator.tab) }
        case .shortcut(let shortcut):
            Button("Edit Shortcut", systemImage: "pencil") { navigator.panel = .shortcut(shortcut) }
        }
        if !item.isWidgetOnly { FavoriteButton(ref: item.ref, model: model) }
    }
}

struct FavoriteButton: View {
    let ref: PinRef
    let model: OrbitModel

    var body: some View {
        let on = model.board.favorites.contains(ref)
        Button(on ? "Remove from Favorites" : "Add to Favorites", systemImage: on ? "star.slash" : "star") {
            model.updateBoard { $0.setFavorite(ref, !on) }
        }
    }
}

private struct BoardTileView: View {
    let tile: BoardContent.Tile
    let model: OrbitModel
    let date: Date
    let size: CGSize
    let captionWidth: CGFloat?
    let tapped: @MainActor (MiniAppTap) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL

    private var app: MiniAppManifest { tile.app }
    private var source: String { "tile:\(app.id)" }

    var body: some View {
        let context = DataContext(snapshot: model.actions.snapshot(model.snapshot, for: app, now: date), date: date)
        VStack(alignment: .leading, spacing: 0) {
            face(context)
                .contentShape(.contextMenuPreview, .rect(cornerRadius: BoardLayout.corner, style: .continuous))
                .contextMenu { menu }
                .orbitZoomSource(source)
            caption
        }
        .frame(width: captionWidth ?? size.width)
    }

    @ViewBuilder private func face(_ context: DataContext) -> some View {
        let widget = WidgetFace(app: app, family: tile.family, context: context, size: size)
        if app.hasTaps(tile.family, in: context) {
            widget.modifier(WidgetTaps(size: size, tapped: tapped))
        } else {
            let link = tile.family == .systemSmall ? app.widgets.systemSmall?.firstLink(in: context) : nil
            Button {
                if let link { tapped(.open(link)) } else { open() }
            } label: {
                widget
            }
            .buttonStyle(.plain)
            .accessibilityHint(link != nil ? "Opens the link of the widget" : app.isWidgetOnly ? "Shows the widgets" : "Opens \(app.name)")
        }
    }

    private var caption: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 6) {
                    SymbolGlyph(symbol: app.symbol)
                        .foregroundStyle(Color.orbitSecondary)
                    Text(app.name)
                        .foregroundStyle(Color.orbitInk)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                        .minimumScaleFactor(0.8)
                }
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: OrbitSpacing.minTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Menu {
                menu
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.orbitSecondary)
                    .frame(width: OrbitSpacing.minTarget, height: OrbitSpacing.minTarget, alignment: .trailing)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Options for \(app.name)")
        }
        .padding(.horizontal, OrbitSpacing.xxs)
    }

    @ViewBuilder private var menu: some View {
        if app.boardFamilies.count > 1 {
            Picker("Size", systemImage: "square.resize", selection: Binding { tile.family } set: { family in
                model.updateBoard { $0.setTile(app.id, family: family) }
            }) {
                ForEach(app.boardFamilies, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.menu)
        }
        Button("App Info", systemImage: "info.circle") { navigator.show(.info(app.id), in: .board) }
        Button("Remove from Board", systemImage: "minus.circle") {
            model.updateBoard { $0.setTile(app.id, family: nil) }
        }
    }

    private func open() {
        navigator.launch(.miniApp(app), from: source, model: model, openURL: openURL)
    }
}

private struct WidgetTaps: ViewModifier {
    let size: CGSize
    let tapped: @MainActor (MiniAppTap) -> Void
    @State private var outsets: [UUID: EdgeInsets] = [:]

    func body(content: Content) -> some View {
        content
            .environment(\.miniAppTapHandler, MiniAppTapHandler(run: tapped, outsets: outsets))
            .coordinateSpace(.named(MiniAppTapHandler.space))
            .onPreferenceChange(MiniAppTapFrames.self) { frames in
                let ids = Array(frames.keys)
                let targets = TapTargets.enlarged(ids.map { frames[$0]! }, in: CGRect(origin: .zero, size: size))
                outsets = Dictionary(uniqueKeysWithValues: zip(ids, targets).map { id, target in
                    let frame = frames[id]!
                    return (id, EdgeInsets(top: frame.minY - target.minY, leading: frame.minX - target.minX,
                                           bottom: target.maxY - frame.maxY, trailing: target.maxX - frame.maxX))
                })
            }
    }
}

private struct BoardEmptyState: View {
    let model: OrbitModel
    let items: [LauncherApp]
    @Environment(Navigator.self) private var navigator

    var body: some View {
        if items.isEmpty {
            LibraryEmptyState(model: model, title: "Your apps and widgets go here")
        } else if !model.board.automatic {
            ContentUnavailableView {
                Label("Your Board is empty", systemImage: "rectangle.3.group")
            } actions: {
                Button("Edit Board") { navigator.panel = .board }
                    .orbitProminent()
                Button("Open Library") { navigator.showLibrary() }
            }
        } else {
            ContentUnavailableView {
                Label("Widgets for other places", systemImage: "square.grid.2x2")
            } description: {
                Text(items.count == 1 ? "\(items[0].name) has no size for the Board." : "None of them has a size for the Board.")
            } actions: {
                if items.count == 1, let app = items[0].miniApp {
                    Button("View Widgets") { navigator.show(.widgets(app.id), in: .board) }
                } else {
                    Button("View Widgets in Library") { navigator.showLibrary(filter: .widgets) }
                }
            }
        }
    }
}

struct LibraryEmptyState: View {
    let model: OrbitModel
    let title: String
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let executor = model.executor
        if executor.isConnected, executor.isSyncing, executor.lastSync == nil {
            ContentUnavailableView {
                ProgressView()
            } description: {
                Text("Looking for your apps…")
            }
        } else {
            ContentUnavailableView {
                Label(title, systemImage: "rectangle.3.group")
            } description: {
                Text("Bring in a file or describe what you want to make.")
            } actions: {
                Button("Add App or Widget") { navigator.add() }
                    .orbitProminent()
                    .controlSize(.large)
                if executor.isConnected {
                    Button("Sync Now") { Task { await model.syncNow() } }
                        .disabled(executor.isSyncing)
                } else {
                    Button("Connect Executor") { navigator.settings([.setup(.executor)]) }
                }
            }
        }
    }
}
