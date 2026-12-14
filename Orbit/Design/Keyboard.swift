import Observation
import SwiftUI
import UIKit

/// Whether the software keyboard is up, for the dismiss item in the system column, and where its top edge lands,
/// for home.
@MainActor
@Observable
final class KeyboardState {
    static let shared = KeyboardState()

    /// The keyboard's top edge in screen points once it has settled; nil while it is hidden. Changes inside the
    /// keyboard's own animation, so views that follow it move with the keyboard.
    private(set) var top: CGFloat?

    /// Derived from the frame, not from the show/hide notifications: a keyboard that shows off screen (folding,
    /// a hardware keyboard) or goes away without a hide notification must not leave the dismiss item behind.
    var isVisible: Bool { top != nil }

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { note in
            let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0
            MainActor.assumeIsolated { KeyboardState.shared.follow(end: end, duration: duration) }
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeyboardState.shared.follow(end: nil, duration: 0.25) }
        }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeyboardState.shared.follow(end: nil, duration: 0) }
        }
    }

    private func follow(end: CGRect?, duration: Double) {
        // A frame below the screen (or an empty one) means no keyboard over the content.
        let screen = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first
        let newTop = end.flatMap { $0.isEmpty || $0.minY >= (screen?.bounds.maxY ?? .infinity) ? nil : $0.minY }
        guard newTop != top else { return }
        // The spring the system keyboard slides with (its curve has no public name), so a follower stays on its edge.
        withAnimation(duration > 0 ? .interpolatingSpring(mass: 3, stiffness: 1000, damping: 500) : nil) {
            top = newTop
        }
    }

    /// Ends editing in whichever field has focus, also one in a sheet.
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// The symbol-only item that hides the keyboard, only in the iPhone Duo's system column (also in sheets, via
/// `orbitSystemColumn`). Elsewhere there is none.
struct DismissKeyboardButton: View {
    var body: some View {
        Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { KeyboardState.dismiss() }
            .labelStyle(.iconOnly)
    }
}

extension EnvironmentValues {
    /// Whether the iPhone Duo's system column is on screen, so sheets can put the hide-keyboard item there too.
    /// Set by `ContentView` from the same check that places its own column items; false on other devices.
    @Entry var orbitSystemColumn = false
    /// The width the iPhone Duo's system column takes at the trailing edge of the inner display, 0 elsewhere.
    /// Settings keeps its column of cards and its panel clear of it.
    @Entry var orbitSystemColumnWidth: CGFloat = 0
}

extension View {
    /// A tap on the empty surface behind this view hides the keyboard; controls on top still get their taps.
    func dismissesKeyboardOnBackgroundTap(_ unfocus: @escaping () -> Void = {}) -> some View {
        background {
            Color.clear
                .contentShape(.rect)
                .onTapGesture {
                    unfocus()
                    KeyboardState.dismiss()
                }
                .accessibilityHidden(true)
        }
    }
}

/// Marks the field that must stay above the keyboard inside a `liftsAboveKeyboard()` view.
private struct KeyboardLiftField: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Moves the view up by exactly as much as the keyboard would cover its marked field (plus a margin), in step with
/// the keyboard; it stays put when the field is clear of the keyboard. The layout itself never changes, so use it
/// on a view that ignores the keyboard safe area.
private struct LiftsAboveKeyboard: ViewModifier {
    let margin: CGFloat
    /// The marked field's bottom in the view's own space, which the lift doesn't move.
    @State private var fieldBottom: CGFloat?
    /// The view's top in screen space, measured outside the lift.
    @State private var viewTop: CGFloat = 0
    private var keyboard = KeyboardState.shared

    init(margin: CGFloat) {
        self.margin = margin
    }

    /// How far the keyboard would cover the field, plus the margin; 0 when it doesn't or is hidden.
    private var lift: CGFloat {
        guard let fieldBottom, let top = keyboard.top else { return 0 }
        return max(0, viewTop + fieldBottom + margin - top)
    }

    func body(content: Content) -> some View {
        content
            .backgroundPreferenceValue(KeyboardLiftField.self) { anchor in
                GeometryReader { proxy in
                    Color.clear.onChange(of: anchor.map { proxy[$0].maxY }, initial: true) { fieldBottom = $1 }
                }
            }
            .offset(y: -lift)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { viewTop = $0 }
    }
}

/// Fades the view out and lets it sink a little while the keyboard is up, in step with the keyboard.
private struct HidesWithKeyboard: ViewModifier {
    private var keyboard = KeyboardState.shared

    init() {}

    func body(content: Content) -> some View {
        let hidden = keyboard.top != nil
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? 24 : 0)
            .allowsHitTesting(!hidden)
            .accessibilityHidden(hidden)
    }
}

extension View {
    /// The field a `liftsAboveKeyboard()` ancestor keeps visible.
    func keyboardLiftField() -> some View {
        anchorPreference(key: KeyboardLiftField.self, value: .bounds) { $0 }
    }

    /// See `LiftsAboveKeyboard`.
    func liftsAboveKeyboard(margin: CGFloat = 12) -> some View {
        modifier(LiftsAboveKeyboard(margin: margin))
    }

    /// Hides the view (the dock, the arc) while the keyboard is up.
    func hidesWithKeyboard() -> some View {
        modifier(HidesWithKeyboard())
    }
}
