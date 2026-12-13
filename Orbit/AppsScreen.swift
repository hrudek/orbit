import SwiftUI

/// The launcher: every mini-app (long-press pins one to the dock or the sidebar), shortcuts and links (empty until
/// the user adds some), and system pages.
/// The field at the bottom finds an app, or asks Orbit when nothing matches.
struct AppsScreen: View {
    let apps: [MiniAppManifest]
    let synced: Bool
    let close: () -> Void
    let open: (OrbitDestination) -> Void
    let newMiniApp: () -> Void
    let ask: (String) -> Void
    let isPinned: (String, PinPlace) -> Bool
    let togglePin: (String, PinPlace) -> Void
    @State private var query = ""
    @Environment(\.orbitTheme) private var theme

    private var matches: [MiniAppManifest] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter { $0.name.localizedStandardContains(query) || ($0.summary?.localizedStandardContains(query) ?? false) }
    }

    var body: some View {
        OrbitWindow(title: "Apps", icon: .system("square.grid.2x2"), close: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section("Mini-apps", trailing: synced ? "synced" : nil) {
                        grid {
                            ForEach(matches) { app in
                                tile(app.name, action: { open(.miniApp(app.id)) }) {
                                    OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 56)
                                }
                                .contextMenu {
                                    PinMenuItems(isPinned: { isPinned(app.id, $0) }, toggle: { togglePin(app.id, $0) })
                                }
                            }
                            tile("New", action: newMiniApp) {
                                OrbitSystemIcon(symbol: "plus", size: 56, dashed: true)
                            }
                        }
                    }
                    section("Shortcuts and links") {
                        HStack(alignment: .top, spacing: 14) {
                            OrbitSystemIcon(symbol: "link", size: 56)
                                .opacity(0.6)
                            Text("Shortcuts and links you add show up here. You can pin them to the dock.")
                                .font(.footnote)
                                .foregroundStyle(theme.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    section("System") {
                        grid {
                            tile("Settings", action: { open(.settings) }) {
                                OrbitSystemIcon(symbol: "gearshape", size: 56)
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
            open(.miniApp(app.id))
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
