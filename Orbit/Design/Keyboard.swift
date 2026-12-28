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
