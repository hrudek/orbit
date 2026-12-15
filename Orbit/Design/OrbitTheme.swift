import SwiftUI

/// One style layer: every screen reads its colors, surfaces, radii and clock type from here. Values follow
/// docs/design/tokens.json from the design concept in PR #4 (closed; commit bee2bfb).
struct OrbitTheme: Equatable {
    var night: Bool

    // MARK: Colors

    var accent: Color { night ? Color(hex: 0xB9A6FF) : Color(hex: 0x6A4DF0) }

    /// Text and symbols on an accent fill.
    var onAccent: Color { night ? Color(hex: 0x1D1934) : .white }

    /// Green, only for steps and the "active" state.
    var ok: Color { night ? Color(hex: 0x5BE39A) : Color(hex: 0x1FA463) }

    var primary: Color { night ? Color(hex: 0xF3F1FF) : Color(hex: 0x1D1934) }

    var secondary: Color { primary.opacity(night ? 0.72 : 0.62) }
    var tertiary: Color { primary.opacity(0.42) }

    /// Glass tint of panels such as the sidebar, dock and chips.
    var panelFill: Color { night ? Color(hex: 0x141838, opacity: 0.52) : Color.white.opacity(0.62) }

    /// The prompt field: the brightest surface on home.
    var fieldFill: Color { night ? Color(hex: 0x1E2248, opacity: 0.68) : Color.white.opacity(0.82) }

    /// App windows are nearly opaque so they stand apart from the system around them.
    var windowFill: Color { night ? Color(hex: 0x171B3F, opacity: 0.9) : Color(hex: 0xF8F6FF, opacity: 0.92) }

    /// A row or card inside a window.
    var rowFill: Color { night ? Color.white.opacity(0.07) : Color.white.opacity(0.75) }

    var edge: Color { night ? Color.white.opacity(0.14) : Color.white.opacity(0.75) }

    var shadow: Color { night ? Color(hex: 0x000014, opacity: 0.35) : Color(hex: 0x463278, opacity: 0.16) }

    /// Dims home behind the drawer.
    var scrim: Color { Color.black.opacity(night ? 0.45 : 0.22) }

    // MARK: Shape

    var fieldRadius: CGFloat { 16 }
    var panelRadius: CGFloat { 20 }
    var dockRadius: CGFloat { 24 }
    var windowRadius: CGFloat { 30 }
    var itemRadius: CGFloat { 10 }
    var appIconRadius: CGFloat { 14 }
    var sidebarWidth: CGFloat { 236 }

    // MARK: Type

    /// A bold, tight clock.
    func clockFont(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold)
    }

    func clockTracking(_ size: CGFloat) -> CGFloat {
        -size * 0.05
    }
}

extension EnvironmentValues {
    @Entry var orbitTheme = OrbitTheme(night: false)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

enum OrbitSurfaceKind {
    case panel, field, window, row
}

/// Frosted glass with the theme's edge and shadow.
private struct OrbitSurface<S: InsettableShape>: ViewModifier {
    let kind: OrbitSurfaceKind
    let shape: S
    @Environment(\.orbitTheme) private var theme

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    if kind != .row {
                        shape.fill(kind == .window ? Material.regularMaterial : Material.ultraThinMaterial)
                    }
                    shape.fill(fillColor)
                }
            }
            .overlay { shape.strokeBorder(theme.edge, lineWidth: kind == .row ? 0 : 0.75) }
            .shadow(color: kind == .row ? .clear : theme.shadow, radius: kind == .window ? 32 : 18, y: kind == .window ? 12 : 8)
    }

    private var fillColor: Color {
        switch kind {
        case .panel: theme.panelFill
        case .field: theme.fieldFill
        case .window: theme.windowFill
        case .row: theme.rowFill
        }
    }
}

extension View {
    func orbitSurface(_ kind: OrbitSurfaceKind, radius: CGFloat) -> some View {
        modifier(OrbitSurface(kind: kind, shape: RoundedRectangle(cornerRadius: radius, style: .continuous)))
    }

    func orbitSurface(_ kind: OrbitSurfaceKind, in shape: some InsettableShape) -> some View {
        modifier(OrbitSurface(kind: kind, shape: shape))
    }
}

/// The Orbit mark: the app icon itself (light and dark variants), with the icon's rounded corners.
struct OrbitLogo: View {
    var size: CGFloat = 22

    var body: some View {
        Image("OrbitIcon")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The round menu button (☰) that opens the drawer or brings back the collapsed sidebar, with a dot when a status
/// needs attention.
struct OrbitButton: View {
    let needsAttention: Bool
    let action: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.primary)
                .frame(width: 40, height: 40)
                .orbitSurface(.panel, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if needsAttention {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 9, height: 9)
                            .offset(x: -1, y: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Menu")
    }
}

/// A mini-app's icon: a rounded square.
struct OrbitAppIcon: View {
    /// An SF Symbol name, or an emoji (shortcuts may use one).
    let symbol: String
    let tint: Color
    var size: CGFloat = 44
    /// The App Store app's or website's icon that shows instead, once downloaded.
    var artwork: Artwork?
    var badge: ShortcutBadge?
    var badgeSize: CGFloat = 20
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        icon.overlay(alignment: .bottomTrailing) {
            if let badge {
                Image(systemName: badge.symbol)
                    .font(.system(size: badgeSize / 2 + 1, weight: .semibold))
                    .foregroundStyle(theme.onAccent)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(theme.accent, in: Circle())
                    .overlay(Circle().stroke(theme.onAccent, lineWidth: 1))
                    .offset(x: 2, y: 2)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var icon: some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.appIconRadius * size / 52, size / 2), style: .continuous)
        if let artwork, let icon = AppIconCache.shared.icon(artwork) {
            if icon.onTile {
                icon.image
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size * 0.16)
                    .frame(width: size, height: size)
                    .background(Color.white, in: shape)
            } else {
                icon.image
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
                    .clipShape(shape)
            }
        } else {
            glyph
                .frame(width: size, height: size)
                .background(tint.gradient, in: shape)
        }
    }

    @ViewBuilder private var glyph: some View {
        if AppShortcut.isSymbolName(symbol) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        } else {
            Text(symbol)
                .font(.system(size: size * 0.5))
        }
    }
}

extension LauncherApp {
    var tintColor: Color {
        tint.color(tint: .accentColor)
    }
}

extension AppShortcut {
    var tintColor: Color {
        tint.color(tint: .accentColor)
    }
}

/// A launcher-style icon that is not a mini-app (Apps, New, Settings): the theme's surface with a symbol.
struct OrbitSystemIcon: View {
    let symbol: String
    var size: CGFloat = 44
    var dashed = false
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(theme.appIconRadius * size / 52, size / 2), style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.38, weight: .medium))
            .foregroundStyle(dashed ? theme.accent : theme.primary)
            .frame(width: size, height: size)
            .background {
                if dashed {
                    shape.strokeBorder(theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                } else {
                    shape.fill(theme.rowFill)
                }
            }
    }
}

/// A small colored dot and text, as status lines show them.
struct StatusDot: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(color)
    }
}
