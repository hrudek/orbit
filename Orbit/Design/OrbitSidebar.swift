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
                .padding(.vertical, 3)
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
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
        }
        // The 44 pt buttons set the row height; the padding keeps the logo where the 30 pt buttons had it.
        .padding(.horizontal, 18)
        .padding(.top, 7)
        .padding(.bottom, 3)
    }

    @ViewBuilder private var navigation: some View {
        VStack(alignment: .leading, spacing: 2) {
            row("Home", symbol: "house", destination: .overview)
            row("Apps", symbol: "square.grid.2x2", destination: .apps)
        }
    }

    /// One "Pinned" section for everything pinned to the sidebar: mini-apps and shortcuts to other apps.
    private var pinnedApps: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Pinned", trailing: content.synced ? "synced" : nil)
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
                .accessibilityAddTraits(app.destination != nil && content.current == app.destination ? .isSelected : [])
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
                .accessibilityHidden(true)
            Text(device.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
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
                        }
                    }
                    .orbitHitTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .accessibilityValue(content.needsAttention ? "Needs attention" : "")
            .accessibilityAddTraits(selected ? .isSelected : [])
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
        .accessibilityAddTraits(content.current == destination ? .isSelected : [])
    }

    private func sectionTitle(_ title: String, trailing: String? = nil) -> some View {
        HStack {
            Text(title)
                .font(.caption.weight(.medium))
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
            .frame(minHeight: OrbitSpacing.minTarget)
            .contentShape(.rect)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: theme.itemRadius, style: .continuous)
                        .fill(theme.rowFill)
                }
            }
    }
}

private extension View {
    func rowChrome(selected: Bool) -> some View {
        modifier(RowChrome(selected: selected))
    }
}

/// The `sidebar.left` toggle at the top of the sidebar on the inner display. The menu button on home
/// or a swipe from the left edge brings the sidebar back.
struct SidebarToggle: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.body)
                .frame(width: 30, height: 30)
                .orbitHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide sidebar")
    }
}
