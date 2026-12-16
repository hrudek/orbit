import SwiftUI

struct AppsScreen: View {
    let apps: [LauncherApp]
    let close: () -> Void
    let launch: (LauncherApp) -> Void
    let newMiniApp: () -> Void
    let ask: (String) -> Void
    let isPinned: (PinRef, PinPlace) -> Bool
    let togglePin: (PinRef, PinPlace) -> Void
    let editShortcut: (AppShortcut?) -> Void
    let deleteShortcut: (AppShortcut) -> Void
    @State private var query = ""
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn

    private var sections: LauncherSections {
        LauncherSections(apps, query: query)
    }

    private var matches: [LauncherApp] {
        sections.all
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !sections.widgets.isEmpty { sectionHeader("Apps") }
                grid {
                    ForEach(sections.apps, content: appTile)
                    tile("New", action: newMiniApp) {
                        OrbitSystemIcon(symbol: "plus", size: 56, dashed: true)
                    }
                    .contextMenu {
                        Button("New Mini-App", systemImage: "sparkles", action: newMiniApp)
                        Button("Add Shortcut", systemImage: "arrow.up.forward.app") { editShortcut(nil) }
                    }
                    .accessibilityAction(named: "Add Shortcut") { editShortcut(nil) }
                }
                if !sections.widgets.isEmpty {
                    sectionHeader("Widgets")
                        .padding(.top, OrbitSpacing.xs)
                    grid {
                        ForEach(sections.widgets, content: appTile)
                    }
                }
                if let searched, matches.isEmpty {
                    noMatch(searched)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: OrbitSpacing.xs) {
                if searched != nil, matches.count > 1 {
                    Text("\(matches.count) matches")
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                }
                searchField
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .background {
            Color.clear
                .orbitSurface(.panel, in: Rectangle())
                .ignoresSafeArea()
        }
    }

    private func appTile(_ app: LauncherApp) -> some View {
        tile(app.name, action: { launch(app) }) {
            OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: 56, artwork: app.artwork, badge: app.badge)
        }
        .accessibilityLabel(app.accessibilityName)
        .contextMenu {
            if case .shortcut(let shortcut) = app {
                Button("Edit Shortcut", systemImage: "pencil") { editShortcut(shortcut) }
            }
            if !app.isWidgetOnly {
                PinMenuItems(app: app, isPinned: { isPinned(app.ref, $0) }, toggle: { togglePin(app.ref, $0) })
            }
            if case .shortcut(let shortcut) = app {
                Button("Delete Shortcut", systemImage: "trash", role: .destructive) {
                    deleteShortcut(shortcut)
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(theme.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Apps")
                .font(.title2.bold())
                .foregroundStyle(theme.primary)
            Spacer(minLength: 4)
            if !hasSystemColumn {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.primary)
                        .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                        .background(theme.rowFill, in: Circle())
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(theme.accent)
            TextField("Find an app", text: $query,
                      prompt: Text("Find an app").foregroundStyle(theme.secondary))
                .submitLabel(.go)
                .onSubmit(submit)
                .foregroundStyle(theme.primary)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.secondary)
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(height: 50)
        .orbitSurface(.field, radius: theme.fieldRadius)
    }

    private var searched: String? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? nil : query
    }

    private func submit() {
        guard searched != nil else { return }
        if let app = matches.first, matches.count == 1 {
            launch(app)
        }
    }

    private func noMatch(_ query: String) -> some View {
        VStack(spacing: OrbitSpacing.s) {
            Text("No matching apps")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.primary)
            Button { ask(query) } label: {
                Label("Build “\(query)”", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, OrbitSpacing.m)
                    .frame(minHeight: OrbitSpacing.minTarget)
                    .background(theme.accent.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, OrbitSpacing.xs)
    }

    private func grid<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72, maximum: 96), spacing: 12, alignment: .top)],
                  alignment: .leading, spacing: 16, content: content)
    }

    private func tile<Icon: View>(_ title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                icon()
                Text(title)
                    .font(.caption)
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}
