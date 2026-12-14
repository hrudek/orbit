import SwiftUI

/// What the sidebar shows and does. The same sidebar sits beside home on the inner display and slides in
/// as the drawer from the menu button on the outer one.
struct SidebarContent {
    /// The apps pinned to the sidebar, mini-apps and shortcuts, in pin order. The Apps screen lists all of them.
    let pinned: [LauncherApp]
    /// Mini-apps come from Executor.
    let synced: Bool
    /// A connection needs the user (Executor sign-in, no AI provider): Settings, where the status lives, gets a dot.
    let needsAttention: Bool
    let current: OrbitDestination
    let open: (OrbitDestination) -> Void
    /// A pinned app: a mini-app's window, or the app a shortcut opens.
    let launch: (LauncherApp) -> Void
    /// Long-press on a pinned app.
    let unpin: (PinRef) -> Void
}

struct OrbitSidebar: View {
    let content: SidebarContent
    /// Shown in the drawer; nil beside home.
    var close: (() -> Void)?
    /// Beside home on the inner display: hides the sidebar so home takes the full width.
    var collapse: (() -> Void)?
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn

    var body: some View {
        // The footer sits below the scrolling part, not over it, so it never covers a row at any size.
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    navigation
                    if !content.pinned.isEmpty {
                        pinnedApps
                    }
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
            OrbitLogo(size: 22)
            Text("Orbit")
                .font(.headline)
            Spacer()
            if let collapse {
                SidebarToggle(action: collapse)
            }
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

    /// One "Apps" section for everything pinned to the sidebar: mini-apps and shortcuts to other apps.
    private var pinnedApps: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Apps", trailing: content.synced ? "synced" : nil)
            ForEach(content.pinned) { app in
                Button { content.launch(app) } label: {
                    HStack(spacing: 10) {
                        OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: 24, artwork: app.artwork)
                        Text(app.name)
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .rowChrome(selected: app.destination != nil && content.current == app.destination)
                }
                .buttonStyle(.plain)
                .unpinMenu(from: .sidebar) { content.unpin(app.ref) }
            }
        }
    }

    /// The iPhone Orbit detected and its layout, with the gear to Settings.
    private var footer: some View {
        let device = DeviceInfo.current
        let selected = content.current == .settings
        return HStack(spacing: 10) {
            Image(systemName: "iphone")
                .font(.system(size: 15, weight: .medium))
                .frame(width: 32, height: 32)
                .background(theme.rowFill, in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .fill(theme.ok)
                        .frame(width: 8, height: 8)
                        .overlay { Circle().strokeBorder(theme.panelFill, lineWidth: 1.5) }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(device.subtitle(systemColumn: hasSystemColumn))
                    .font(.caption2)
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { content.open(.settings) } label: {
                Image(systemName: "gearshape")
                    .font(.body)
                    .foregroundStyle(selected ? theme.accent : theme.primary)
                    .frame(width: 34, height: 34)
                    .background {
                        if selected {
                            Circle().fill(theme.accent.opacity(0.15))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if content.needsAttention {
                            Circle()
                                .fill(theme.accent)
                                .frame(width: 7, height: 7)
                                .accessibilityLabel("Needs attention")
                        }
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 6)
    }

    private func row(_ title: String, symbol: String, destination: OrbitDestination) -> some View {
        Button { content.open(destination) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .frame(width: 22)
                    .foregroundStyle(theme.secondary)
                Text(title)
                    .font(.subheadline.weight(content.current == destination ? .semibold : .regular))
                Spacer(minLength: 4)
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
    static let width: CGFloat = 60
    let content: SidebarContent
    let needsAttention: Bool
    let openDrawer: () -> Void
    /// Hides the rail so home takes the full width.
    let collapse: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(spacing: 14) {
            SidebarToggle(action: collapse)
            OrbitButton(needsAttention: needsAttention, action: openDrawer)
            icon("house", label: "Home", destination: .overview)
            icon("square.grid.2x2", label: "Apps", destination: .apps)
            ForEach(content.pinned.prefix(6)) { app in
                Button { content.launch(app) } label: {
                    OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: 28, artwork: app.artwork)
                        .padding(4)
                        .background {
                            if app.destination != nil && content.current == app.destination {
                                Circle().fill(theme.accent.opacity(0.15))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.name)
                .unpinMenu(from: .sidebar) { content.unpin(app.ref) }
            }
            Spacer(minLength: 8)
            icon("gearshape", label: "Settings", destination: .settings)
        }
        .padding(.vertical, 12)
        .frame(width: Self.width)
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

/// The `sidebar.left` toggle at the top of the sidebar and the rail on the inner display. The menu button on home
/// or a swipe from the left edge brings the sidebar back.
struct SidebarToggle: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.body)
                .frame(width: 30, height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide sidebar")
    }
}
