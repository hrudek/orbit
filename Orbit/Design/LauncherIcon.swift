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
            let tile = tile
            SymbolGlyph(symbol: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(glyphColor(on: tile))
                .frame(width: size, height: size)
                .background(Color(tile), in: shape)
                .overlay { shape.strokeBorder(Color(white: 0.5, opacity: 0.25), lineWidth: 0.5) }
        }
    }

    private var tile: Color.Resolved {
        var light = environment
        light.colorScheme = .light
        let color = tint.resolve(in: light)
        let white = 1 - color.opacity
        return Color.Resolved(red: color.red * color.opacity + white, green: color.green * color.opacity + white,
                              blue: color.blue * color.opacity + white)
    }

    private func glyphColor(on tile: Color.Resolved) -> Color {
        let luminance = Double(0.2126 * tile.linearRed + 0.7152 * tile.linearGreen + 0.0722 * tile.linearBlue)
        return IconGlyph.isDark(onLuminance: luminance) ? Color(hex: IconGlyph.dark) : .white
    }
}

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
