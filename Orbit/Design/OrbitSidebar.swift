import SwiftUI

/// A status line in the sidebar: Executor sync, AI provider, Data access, Watch.
struct SidebarStatus: Identifiable {
    let area: SetupArea
    let title: String
    let status: SetupStatus

    var id: SetupArea { area }
}

/// What the sidebar shows and does. The same sidebar sits beside home on the inner display and slides in
/// as the drawer from the Orbit button on the outer one.
struct SidebarContent {
    let apps: [MiniAppManifest]
    /// Mini-apps come from Executor.
    let synced: Bool
    let statuses: [SidebarStatus]
    let current: OrbitDestination
    let version: String
    let open: (OrbitDestination) -> Void
    let newMiniApp: () -> Void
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
                    status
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
            ForEach(content.apps) { app in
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

    @ViewBuilder private var status: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Status")
            if theme.isGlass {
                VStack(spacing: 0) {
                    ForEach(content.statuses) { item in
                        Button { content.open(.setup(item.area)) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.area.symbol)
                                    .font(.caption)
                                    .frame(width: 18)
                                    .foregroundStyle(theme.secondary)
                                Text(item.title)
                                    .font(.footnote)
                                Spacer(minLength: 4)
                                StatusDot(text: item.status.text, color: item.status.color)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
                .orbitSurface(.row, radius: theme.itemRadius + 2)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                          alignment: .leading, spacing: 10) {
                    ForEach(content.statuses) { item in
                        Button { content.open(.setup(item.area)) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Circle().fill(item.status.color).frame(width: 6, height: 6)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.caption.weight(.semibold))
                                    Text(item.status.text)
                                        .font(.caption2)
                                        .foregroundStyle(theme.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 2) {
            row("Logs", symbol: "list.bullet.rectangle", destination: .logs)
            row("Settings", symbol: "gearshape", destination: .settings, trailing: content.version)
        }
    }

    private func row(_ title: String, symbol: String, destination: OrbitDestination, trailing: String? = nil) -> some View {
        Button { content.open(destination) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .frame(width: 22)
                    .foregroundStyle(theme.secondary)
                Text(title)
                    .font(.subheadline.weight(content.current == destination ? .semibold : .regular))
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
/// sidebar as a drawer, so status stays one tap away.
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
            ForEach(content.apps.prefix(6)) { app in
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
            icon("list.bullet.rectangle", label: "Logs", destination: .logs)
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
