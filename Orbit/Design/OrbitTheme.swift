import SwiftUI

/// One style layer for both designs: every shared screen reads its colors, surfaces, radii and clock type from
/// here, so E "Bergsee" and F "Horizon" differ only in the theme and the home layout. Values follow
/// docs/design/tokens.json on the design branch.
struct OrbitTheme: Equatable {
    var design: OrbitDesign
    var night: Bool

    var isGlass: Bool { design == .bergsee }

    // MARK: Colors

    var accent: Color {
        switch design {
        case .bergsee: night ? Color(hex: 0xB9A6FF) : Color(hex: 0x6A4DF0)
        case .horizon: night ? Color(hex: 0xFF7A57) : Color(hex: 0xF05A35)
        }
    }

    /// Text and symbols on an accent fill.
    var onAccent: Color {
        design == .bergsee && night ? Color(hex: 0x1D1934) : .white
    }

    /// Green, only for steps and the "active" state.
    var ok: Color { night ? Color(hex: 0x5BE39A) : Color(hex: 0x1FA463) }

    var primary: Color {
        switch design {
        case .bergsee: night ? Color(hex: 0xF3F1FF) : Color(hex: 0x1D1934)
        case .horizon: night ? Color(hex: 0xF4F4F8) : Color(hex: 0x15151C)
        }
    }

    var secondary: Color { primary.opacity(night ? 0.72 : 0.62) }
    var tertiary: Color { primary.opacity(0.42) }

    /// Glass tint (E) or solid fill (F) of panels such as the sidebar, dock and chips.
    var panelFill: Color {
        switch design {
        case .bergsee: night ? Color(hex: 0x141838, opacity: 0.52) : Color.white.opacity(0.62)
        case .horizon: night ? Color(hex: 0x17171F) : Color.white
        }
    }

    /// The prompt field: the brightest surface on home.
    var fieldFill: Color {
        switch design {
        case .bergsee: night ? Color(hex: 0x1E2248, opacity: 0.68) : Color.white.opacity(0.82)
        case .horizon: night ? Color(hex: 0x1D1D26) : Color.white
        }
    }

    /// App windows are nearly opaque so they stand apart from the system around them.
    var windowFill: Color {
        switch design {
        case .bergsee: night ? Color(hex: 0x171B3F, opacity: 0.9) : Color(hex: 0xF8F6FF, opacity: 0.92)
        case .horizon: night ? Color(hex: 0x111117) : Color.white
        }
    }

    /// A row or card inside a window.
    var rowFill: Color {
        switch design {
        case .bergsee: night ? Color.white.opacity(0.07) : Color.white.opacity(0.75)
        case .horizon: night ? Color.white.opacity(0.06) : Color(hex: 0xF3F3F6)
        }
    }

    var edge: Color {
        switch design {
        case .bergsee: night ? Color.white.opacity(0.14) : Color.white.opacity(0.75)
        case .horizon: night ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
        }
    }

    var shadow: Color {
        switch design {
        case .bergsee: night ? Color(hex: 0x000014, opacity: 0.35) : Color(hex: 0x463278, opacity: 0.16)
        case .horizon: night ? Color.black.opacity(0.4) : Color.black.opacity(0.08)
        }
    }

    /// Dims home behind the drawer.
    var scrim: Color { Color.black.opacity(night ? 0.45 : 0.22) }

    // MARK: Shape

    var fieldRadius: CGFloat { isGlass ? 16 : 27 }
    var panelRadius: CGFloat { isGlass ? 20 : 22 }
    var dockRadius: CGFloat { isGlass ? 24 : 30 }
    var windowRadius: CGFloat { isGlass ? 30 : 34 }
    var itemRadius: CGFloat { isGlass ? 10 : 12 }
    var appIconRadius: CGFloat { isGlass ? 14 : 100 }
    var sidebarWidth: CGFloat { isGlass ? 236 : 260 }

    // MARK: Type

    /// E: bold, tight clock. F: thin, oversized clock.
    func clockFont(_ size: CGFloat) -> Font {
        isGlass ? .system(size: size, weight: .bold) : .system(size: size * 1.15, weight: .thin)
    }

    func clockTracking(_ size: CGFloat) -> CGFloat {
        isGlass ? -size * 0.05 : -size * 0.03
    }
}

extension EnvironmentValues {
    @Entry var orbitTheme = OrbitTheme(design: .default, night: false)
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

/// Frosted glass in E, a solid fill in F, with the theme's edge and shadow.
private struct OrbitSurface<S: InsettableShape>: ViewModifier {
    let kind: OrbitSurfaceKind
    let shape: S
    @Environment(\.orbitTheme) private var theme

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    if theme.isGlass && kind != .row {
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

/// A mini-app's icon: a rounded square in E, a circle in F.
struct OrbitAppIcon: View {
    /// An SF Symbol name, or an emoji (shortcuts may use one).
    let symbol: String
    let tint: Color
    var size: CGFloat = 44
    /// The App Store app's or website's icon that shows instead, once downloaded.
    var artwork: Artwork?
    @Environment(\.orbitTheme) private var theme

    var body: some View {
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
