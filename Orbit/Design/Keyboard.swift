import Observation
import SwiftUI
import UIKit

/// Whether the software keyboard is up, for the dismiss item in the system column.
@MainActor
@Observable
final class KeyboardState {
    static let shared = KeyboardState()

    private(set) var isVisible = false

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeyboardState.shared.isVisible = true }
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeyboardState.shared.isVisible = false }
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
