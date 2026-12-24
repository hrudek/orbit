import SwiftUI

enum OrbitSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    static let minTarget: CGFloat = 44
    static let smallControl: CGFloat = 32
}

enum OrbitMotion {
    static let standard: Double = 0.25
    static let reduced: Double = 0.12
    static let toast: Double = 2.2
    static let toastAccessible: Double = 6

    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: reduced) : .smooth(duration: standard)
    }
}

extension View {
    func orbitHitTarget() -> some View {
        frame(minWidth: OrbitSpacing.minTarget, minHeight: OrbitSpacing.minTarget)
            .contentShape(.rect)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    static let orbitCanvas = Color(uiColor: .systemGroupedBackground)
    static let orbitSurface = Color(uiColor: .secondarySystemGroupedBackground)
    static let orbitInk = Color(uiColor: .label)
    static let orbitOnInk = Color(uiColor: .systemBackground)
    static let orbitSecondary = Color(uiColor: .secondaryLabel)
    static let orbitHairline = Color(uiColor: .separator)
}

extension View {
    /// The one main action of a screen. The label color follows the ink tint, which is light in dark mode.
    func orbitProminent() -> some View {
        buttonStyle(.borderedProminent).foregroundStyle(Color.orbitOnInk)
    }
}
