import SwiftUI

enum OrbitSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24

    static let screenInset: CGFloat = m
    static let minTarget: CGFloat = 44
    static let smallControl: CGFloat = 32
}

extension OrbitTheme {
    var cardRadius: CGFloat { 14 }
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

extension View {
    func orbitHitTarget() -> some View {
        frame(minWidth: OrbitSpacing.minTarget, minHeight: OrbitSpacing.minTarget)
            .contentShape(.rect)
    }
}
