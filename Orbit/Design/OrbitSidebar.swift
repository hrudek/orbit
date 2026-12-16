import SwiftUI

struct SidebarContent {
    let pinned: [LauncherApp]
    let needsAttention: Bool
    let current: OrbitDestination
    let open: (OrbitDestination) -> Void
    let launch: (LauncherApp) -> Void
    let unpin: (PinRef) -> Void
}

struct OrbitSidebar: View {
    let content: SidebarContent
    var close: (() -> Void)?
    var collapse: (() -> Void)?
    @AccessibilityFocusState private var closeFocused: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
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
                .accessibilityFocused($closeFocused)
                .onAppear { closeFocused = true }
            }
        }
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

    private var pinnedApps: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionTitle("Pinned")
            ForEach(content.pinned) { app in
                Button { content.launch(app) } label: {
                    HStack(spacing: 10) {
                        OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: 24, artwork: app.artwork,
                                     badge: app.badge, badgeSize: 12)
                        Text(app.name)
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .rowChrome(selected: app.destination != nil && content.current == app.destination)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.accessibilityName)
                .accessibilityAddTraits(app.destination != nil && content.current == app.destination ? .isSelected : [])
                .unpinMenu(for: app, from: .sidebar) { content.unpin(app.ref) }
            }
        }
    }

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

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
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
