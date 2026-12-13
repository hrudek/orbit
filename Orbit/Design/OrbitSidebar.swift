import SwiftUI

/// What the sidebar shows and does. The same sidebar sits beside home on the inner display and slides in
/// as the drawer from the Orbit button on the outer one.
struct SidebarContent {
    /// The mini-apps pinned to the sidebar, in pin order; Apps lists all of them.
    let pinned: [MiniAppManifest]
    /// Mini-apps come from Executor.
    let synced: Bool
    /// A connection needs the user (Executor sign-in, no AI provider): Settings, where the status lives, gets a dot.
    let needsAttention: Bool
    let current: OrbitDestination
    let version: String
    let open: (OrbitDestination) -> Void
    let newMiniApp: () -> Void
    /// Long-press on a pinned mini-app.
    let unpin: (String) -> Void
}

struct OrbitSidebar: View {
    let content: SidebarContent
    /// Shown in the drawer; nil beside home.
    var close: (() -> Void)?
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        // The footer sits below the scrolling part, not over it, so it never covers a row at any size.
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    navigation
                    miniApps
                    shortcuts
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            Divider()
                .overlay(theme.edge)
                .padding(.horizontal, 12)
            footer
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .foregroundStyle(theme.primary)
    }

    private var header: some View {
        HStack(spacing: 8) {
            OrbitLogo(size: 18)
            Text("Orbit")
                .font(.headline)
            Spacer()
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var navigation: some View {
        VStack(alignment: .leading, spacing: 2) {
            if theme.isGlass {
                row("Home", symbol: "house", destination: .overview)
                row("Apps", symbol: "square.grid.2x2", destination: .apps)
            } else {
                // F: large, light words instead of icon rows.
                bigRow("Home", destination: .overview)
                bigRow("Apps", destination: .apps)
            }
        }
    }

    private var miniApps: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Mini-apps", trailing: content.synced ? "synced" : nil)
            if content.pinned.isEmpty {
                Text("Pin mini-apps from Apps")
                    .font(.caption)
                    .foregroundStyle(theme.tertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            }
            ForEach(content.pinned) { app in
                Button { content.open(.miniApp(app.id)) } label: {
                    HStack(spacing: 10) {
                        OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 24)
                        Text(app.name)
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .rowChrome(selected: content.current == .miniApp(app.id))
                }
                .buttonStyle(.plain)
                .unpinMenu(from: .sidebar) { content.unpin(app.id) }
            }
            Button(action: content.newMiniApp) {
                Label("New mini-app", systemImage: "plus")
                    .font(.subheadline)
                    .foregroundStyle(theme.accent)
                    .rowChrome(selected: false)
            }
            .buttonStyle(.plain)
        }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("Shortcuts")
            Text("None yet. Shortcuts and links you add in Apps show up here.")
                .font(.caption)
                .foregroundStyle(theme.tertiary)
                .padding(.horizontal, 8)
        }
    }

    private var footer: some View {
        VStack(spacing: 2) {
            row("Settings", symbol: "gearshape", destination: .settings, trailing: content.version,
                attention: content.needsAttention)
        }
    }

    private func row(_ title: String, symbol: String, destination: OrbitDestination, trailing: String? = nil,
                     attention: Bool = false) -> some View {
        Button { content.open(destination) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .frame(width: 22)
                    .foregroundStyle(theme.secondary)
                Text(title)
                    .font(.subheadline.weight(content.current == destination ? .semibold : .regular))
                if attention {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel("Needs attention")
                }
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing)
                        .font(.caption2.monospaced())
                        .foregroundStyle(theme.tertiary)
                        .lineLimit(1)
                }
            }
            .rowChrome(selected: content.current == destination)
        }
        .buttonStyle(.plain)
    }

    private func bigRow(_ title: String, destination: OrbitDestination) -> some View {
        Button { content.open(destination) } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.title3)
                if content.current == destination {
                    Circle().fill(theme.accent).frame(width: 6, height: 6)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 36)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ title: String, trailing: String? = nil) -> some View {
        HStack {
            Text(theme.isGlass ? title : title.uppercased())
                .font(theme.isGlass ? .caption.weight(.medium) : .caption2.weight(.semibold))
                .tracking(theme.isGlass ? 0 : 1.2)
            Spacer()
            if let trailing {
                Label(trailing, systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2)
                    .labelStyle(.titleAndIcon)
            }
        }
        .foregroundStyle(theme.secondary)
        .padding(.horizontal, 8)
        .padding(.bottom, 2)
    }
}

private struct RowChrome: ViewModifier {
    let selected: Bool
    @Environment(\.orbitTheme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .frame(minHeight: 34)
            .contentShape(.rect)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: theme.itemRadius, style: .continuous)
                        .fill(theme.isGlass ? theme.rowFill : theme.accent.opacity(0.12))
                }
            }
    }
}

private extension View {
    func rowChrome(selected: Bool) -> some View {
        modifier(RowChrome(selected: selected))
    }
}

/// F on the inner display: a slim icon rail instead of the full sidebar. The Orbit mark opens the full
/// sidebar as a drawer.
struct OrbitRail: View {
    let content: SidebarContent
    let needsAttention: Bool
    let openDrawer: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(spacing: 14) {
            OrbitButton(needsAttention: needsAttention, action: openDrawer)
            icon("house", label: "Home", destination: .overview)
            icon("square.grid.2x2", label: "Apps", destination: .apps)
            ForEach(content.pinned.prefix(6)) { app in
                Button { content.open(.miniApp(app.id)) } label: {
                    OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 28)
                        .padding(4)
                        .background {
                            if content.current == .miniApp(app.id) {
                                Circle().fill(theme.accent.opacity(0.15))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.name)
                .unpinMenu(from: .sidebar) { content.unpin(app.id) }
            }
            Button(action: content.newMiniApp) {
                Image(systemName: "plus")
                    .font(.body)
                    .foregroundStyle(theme.secondary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New mini-app")
            Spacer(minLength: 8)
            icon("gearshape", label: "Settings", destination: .settings)
        }
        .padding(.vertical, 12)
        .frame(width: 60)
        .frame(maxHeight: .infinity)
        .orbitSurface(.panel, in: Capsule())
    }

    private func icon(_ symbol: String, label: String, destination: OrbitDestination) -> some View {
        let selected = content.current == destination
        return Button { content.open(destination) } label: {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(selected ? theme.accent : theme.primary)
                .frame(width: 36, height: 36)
                .background {
                    if selected {
                        Circle().fill(theme.accent.opacity(0.15))
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
