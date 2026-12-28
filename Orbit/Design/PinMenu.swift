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
    let pinned: Bool
    let toggle: () -> Void

    var body: some View {
        Button(pinned ? "Unpin" : "Pin to Library", systemImage: pinned ? "pin.slash" : "pin", action: toggle)
        AddToHomeScreenButton(app: app)
    }
}

struct PinNote: Identifiable {
    let id = UUID()
    let text: String
    let pinned: Bool
}

struct PinConfirmation: View {
    let note: PinNote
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
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .task(id: note.id) {
            if voiceOver { AccessibilityNotification.Announcement(note.text).post() }
            try? await Task.sleep(for: .seconds(voiceOver ? OrbitMotion.toastAccessible : OrbitMotion.toast))
            if !Task.isCancelled { dismiss() }
        }
    }
}
