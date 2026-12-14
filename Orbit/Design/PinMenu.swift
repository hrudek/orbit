import SwiftUI

/// "Pin to Dock" / "Unpin from Dock" and the same for the sidebar, for a mini-app's context and More menus.
struct PinMenuItems: View {
    let isPinned: (PinPlace) -> Bool
    let toggle: (PinPlace) -> Void

    var body: some View {
        ForEach(PinPlace.allCases, id: \.self) { place in
            let pinned = isPinned(place)
            Button(pinned ? "Unpin from \(place.title)" : "Pin to \(place.title)",
                   systemImage: pinned ? "pin.slash" : "pin") {
                toggle(place)
            }
        }
    }
}

extension View {
    /// Long-press on a pinned item (dock, sidebar): unpin it from there.
    func unpinMenu(from place: PinPlace, unpin: @escaping () -> Void) -> some View {
        contextMenu {
            Button("Unpin from \(place.title)", systemImage: "pin.slash", action: unpin)
        }
    }
}

/// A pin change, confirmed by `PinConfirmation`.
struct PinNote: Identifiable {
    let id = UUID()
    let text: String
    let pinned: Bool
}

/// A short note at the top after a pin change, with a selection haptic. It goes away by itself and never takes a tap.
struct PinConfirmation: View {
    let note: PinNote
    let dismiss: () -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        OrbitIsland(text: note.text) {
            Image(systemName: note.pinned ? "pin.fill" : "pin.slash").foregroundStyle(theme.accent)
        }
        .frame(maxWidth: 320)
        .allowsHitTesting(false)
        .transition(.move(edge: .top).combined(with: .opacity))
        .sensoryFeedback(.selection, trigger: note.id)
        .task(id: note.id) {
            if voiceOver { AccessibilityNotification.Announcement(note.text).post() }
            try? await Task.sleep(for: .seconds(voiceOver ? OrbitMotion.toastAccessible : OrbitMotion.toast))
            if !Task.isCancelled { dismiss() }
        }
    }
}
