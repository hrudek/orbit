import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class KeyboardState {
    static let shared = KeyboardState()

    private(set) var top: CGFloat?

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
        let screen = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first
        let newTop = end.flatMap { $0.isEmpty || $0.minY >= (screen?.bounds.maxY ?? .infinity) ? nil : $0.minY }
        guard newTop != top else { return }
        withAnimation(duration > 0 ? .interpolatingSpring(mass: 3, stiffness: 1000, damping: 500) : nil) {
            top = newTop
        }
    }

    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

struct DismissKeyboardButton: View {
    var body: some View {
        Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { KeyboardState.dismiss() }
            .labelStyle(.iconOnly)
    }
}

extension EnvironmentValues {
    @Entry var orbitSystemColumn = false
    @Entry var orbitSystemColumnWidth: CGFloat = 0
}

extension View {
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

private struct KeyboardLiftField: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

private struct LiftsAboveKeyboard: ViewModifier {
    let margin: CGFloat
    @State private var fieldBottom: CGFloat?
    @State private var viewTop: CGFloat = 0
    private var keyboard = KeyboardState.shared

    init(margin: CGFloat) {
        self.margin = margin
    }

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
    func keyboardLiftField() -> some View {
        anchorPreference(key: KeyboardLiftField.self, value: .bounds) { $0 }
    }

    func liftsAboveKeyboard(margin: CGFloat = 12) -> some View {
        modifier(LiftsAboveKeyboard(margin: margin))
    }

    func hidesWithKeyboard() -> some View {
        modifier(HidesWithKeyboard())
    }
}
