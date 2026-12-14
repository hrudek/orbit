import SwiftUI

/// The launcher: one grid of every app, mini-apps and shortcuts that open other installed apps (long-press pins one
/// to the dock or the sidebar; a shortcut also edits or deletes there). "+" in the header adds a shortcut.
/// Settings is in the sidebar and drawer. The field at the bottom finds an app, or asks Orbit when nothing matches.
struct AppsScreen: View {
    let apps: [LauncherApp]
    let synced: Bool
    let close: () -> Void
    /// A mini-app's window, or the app a shortcut opens.
    let launch: (LauncherApp) -> Void
    let newMiniApp: () -> Void
    let ask: (String) -> Void
    let isPinned: (PinRef, PinPlace) -> Bool
    let togglePin: (PinRef, PinPlace) -> Void
    /// Opens the shortcut sheet: a new shortcut (nil) or this one.
    let editShortcut: (AppShortcut?) -> Void
    let deleteShortcut: (AppShortcut) -> Void
    @State private var query = ""
    @Environment(\.orbitTheme) private var theme

    private var matches: [LauncherApp] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter { app in
            if app.name.localizedStandardContains(query) { return true }
            if case .miniApp(let manifest) = app { return manifest.summary?.localizedStandardContains(query) ?? false }
            return false
        }
    }

    var body: some View {
        OrbitWindow(title: "Apps", icon: .system("square.grid.2x2"), close: close) {
            Button { editShortcut(nil) } label: {
                Image(systemName: "plus")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(theme.primary)
                    .frame(width: 32, height: 32)
                    .background(theme.rowFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add shortcut")
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section("Apps", trailing: synced ? "synced" : nil) {
                        grid {
                            ForEach(matches) { app in
                                tile(app.name, action: { launch(app) }) {
                                    OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: 56, appIconID: app.appIconID)
                                }
                                .contextMenu {
                                    if case .shortcut(let shortcut) = app {
                                        Button("Edit Shortcut", systemImage: "pencil") { editShortcut(shortcut) }
                                    }
                                    PinMenuItems(isPinned: { isPinned(app.ref, $0) }, toggle: { togglePin(app.ref, $0) })
                                    if case .shortcut(let shortcut) = app {
                                        Button("Delete Shortcut", systemImage: "trash", role: .destructive) {
                                            deleteShortcut(shortcut)
                                        }
                                    }
                                }
                            }
                            tile("New", action: newMiniApp) {
                                OrbitSystemIcon(symbol: "plus", size: 56, dashed: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) {
                searchField
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(theme.accent)
            TextField("Find an app or ask Orbit", text: $query,
                      prompt: Text("Find an app or ask Orbit").foregroundStyle(theme.secondary))
                .submitLabel(.go)
                .onSubmit(submit)
                .foregroundStyle(theme.primary)
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .orbitSurface(.field, radius: theme.fieldRadius)
    }

    private func submit() {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if let app = matches.first, matches.count == 1 {
            launch(app)
        } else if matches.isEmpty {
            ask(query)
        }
    }

    private func section<Content: View>(_ title: String, trailing: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.secondary)
                Spacer()
                if let trailing {
                    Label(trailing, systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                        .foregroundStyle(theme.secondary)
                }
            }
            content()
        }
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
