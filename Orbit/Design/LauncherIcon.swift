import SwiftUI

struct LauncherIcon: View {
    let item: LauncherApp
    var size: CGFloat = 40

    var body: some View {
        OrbitAppIcon(symbol: item.icon, tint: item.tintColor, size: size, artwork: item.artwork, badge: item.badge)
            .accessibilityHidden(true)
    }
}

struct OrbitAppIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 44
    var artwork: Artwork?
    var badge: ShortcutBadge?
    @Environment(\.self) private var environment

    var body: some View {
        let badgeSize = max(14, size * 0.36)
        icon.overlay(alignment: .bottomTrailing) {
            if let badge {
                Image(systemName: badge.symbol)
                    .font(.system(size: badgeSize / 2, weight: .bold))
                    .foregroundStyle(Color.orbitOnInk)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(Color.orbitInk, in: Circle())
                    .overlay(Circle().stroke(Color.orbitOnInk, lineWidth: 1))
                    .offset(x: 3, y: 3)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var icon: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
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
            SymbolGlyph(symbol: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(glyphColor)
                .frame(width: size, height: size)
                .background(tint, in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5) }
        }
    }

    /// Dark or white, whichever has more contrast on the tint.
    private var glyphColor: Color {
        let color = tint.resolve(in: environment)
        let luminance = 0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue
        return (luminance + 0.05) / 0.0585 > 1.05 / (luminance + 0.05) ? Color(hex: 0x17191C) : .white
    }
}

/// The symbol of an app: an SF Symbol or an emoji.
struct SymbolGlyph: View {
    let symbol: String

    var body: some View {
        if AppShortcut.isSymbolName(symbol) {
            Image(systemName: symbol)
        } else {
            Text(symbol)
        }
    }
}

extension LauncherApp {
    var tintColor: Color {
        tint.color(tint: .accentColor)
    }
}
