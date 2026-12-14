import SwiftUI

/// Shared spacing, hit-target and motion values. New and touched UI uses these instead of literals; colors, surfaces
/// and radii stay in `OrbitTheme`.
enum OrbitSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24

    /// Side inset of window content; home keeps `l`.
    static let screenInset: CGFloat = m
    /// Smallest tappable area (Apple HIG).
    static let minTarget: CGFloat = 44
    /// Visible size of a small round control such as close, back or send.
    static let smallControl: CGFloat = 32
}

extension OrbitTheme {
    /// A card or grouped block inside a window.
    var cardRadius: CGFloat { 14 }
    /// A chat bubble or confirmation card.
    var messageRadius: CGFloat { 18 }
}

/// Animation lengths; with Reduce Motion a short fade replaces movement.
enum OrbitMotion {
    static let standard: Double = 0.25
    static let reduced: Double = 0.12
    /// How long a transient confirmation stays on screen.
    static let toast: Double = 2.2
    /// The same, while VoiceOver is running.
    static let toastAccessible: Double = 6

    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: reduced) : .smooth(duration: standard)
    }
}

extension View {
    /// Grows the tappable area to at least 44 × 44 pt without changing what is drawn.
    func orbitHitTarget() -> some View {
        frame(minWidth: OrbitSpacing.minTarget, minHeight: OrbitSpacing.minTarget)
            .contentShape(.rect)
    }
}
