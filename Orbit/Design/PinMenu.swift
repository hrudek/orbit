import SwiftUI

extension EnvironmentValues {
    @Entry var homeScreenApp: Binding<MiniAppManifest?> = .constant(nil)
}

struct AddToHomeScreenButton: View {
    let app: LauncherApp
    @Environment(\.homeScreenApp) private var selection

    var body: some View {
        if case .miniApp(let manifest) = app, !manifest.isWidgetOnly {
            Button("Add to Home Screen", systemImage: "plus.app") {
                selection.wrappedValue = manifest
            }
        }
    }
}

struct PinMenuItems: View {
    let app: LauncherApp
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
        AddToHomeScreenButton(app: app)
    }
}

extension View {
    func unpinMenu(for app: LauncherApp, from place: PinPlace, unpin: @escaping () -> Void) -> some View {
        contextMenu {
            AddToHomeScreenButton(app: app)
            Button("Unpin from \(place.title)", systemImage: "pin.slash", action: unpin)
        }
    }
}

struct PinNote: Identifiable {
    let id = UUID()
    let text: String
    let pinned: Bool
}

struct PinConfirmation: View {
    let note: PinNote
    let edge: Edge
    let dismiss: () -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        OrbitIsland(text: note.text) {
            Image(systemName: note.pinned ? "pin.fill" : "pin.slash").foregroundStyle(theme.accent)
        }
        .frame(maxWidth: 320)
        .allowsHitTesting(false)
        .transition(reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity))
        .task(id: note.id) {
            if voiceOver { AccessibilityNotification.Announcement(note.text).post() }
            try? await Task.sleep(for: .seconds(voiceOver ? OrbitMotion.toastAccessible : OrbitMotion.toast))
            if !Task.isCancelled { dismiss() }
        }
    }
}
