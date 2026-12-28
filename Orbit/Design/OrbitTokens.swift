import SwiftUI

enum OrbitSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20

    static let minTarget: CGFloat = 44
    static let smallControl: CGFloat = 32
}

extension OrbitTheme {
    var messageRadius: CGFloat { 18 }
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

private struct RisingTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }
}

extension View {
    /// How a note at the bottom of the screen comes and goes.
    func risingTransition() -> some View {
        modifier(RisingTransition())
    }

    func orbitHitTarget() -> some View {
        frame(minWidth: OrbitSpacing.minTarget, minHeight: OrbitSpacing.minTarget)
            .contentShape(.rect)
    }
}
