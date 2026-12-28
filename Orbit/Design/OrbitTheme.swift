import SwiftUI

struct OrbitTheme: Equatable {
    var night: Bool
    var increasedContrast = false

    var accent: Color { night ? Color(hex: 0xB9A6FF) : Color(hex: 0x6A4DF0) }

    var onAccent: Color { night ? Color(hex: 0x1D1934) : .white }

    var ok: Color { night ? Color(hex: 0x5BE39A) : Color(hex: 0x1FA463) }

    var warning: Color { night ? Color(hex: 0xFFC46B) : Color(hex: 0x9A4B00) }

    var critical: Color { night ? Color(hex: 0xFF8A8A) : Color(hex: 0xB3202C) }

    var primary: Color { night ? Color(hex: 0xF3F1FF) : Color(hex: 0x1D1934) }

    var secondary: Color { primary.opacity(increasedContrast ? 0.88 : night ? 0.72 : 0.62) }
    var tertiary: Color { primary.opacity(increasedContrast ? 0.75 : 0.42) }

    var fieldFill: Color { night ? Color(hex: 0x1E2248, opacity: 0.68) : Color.white.opacity(0.82) }

    var windowFill: Color { night ? Color(hex: 0x171B3F, opacity: 0.9) : Color(hex: 0xF8F6FF, opacity: 0.92) }

    var rowFill: Color { night ? Color.white.opacity(increasedContrast ? 0.14 : 0.07) : Color.white.opacity(increasedContrast ? 1 : 0.75) }

    var edge: Color { night ? Color.white.opacity(0.14) : Color.white.opacity(0.75) }

    var sheetFill: Color { night ? Color(hex: 0x1B1C25) : Color(hex: 0xEEF0FA) }

    var glassEdge: Color { Color.white.opacity(night ? 0.26 : 0.55) }

    var panelRadius: CGFloat { 20 }
    var tileRadius: CGFloat { 26 }
    var appIconRadius: CGFloat { 14 }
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

struct OrbitAppIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 44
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
