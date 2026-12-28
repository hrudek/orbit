import SwiftUI

/// The bar of a settings page: the system's Back, and Home where that leads elsewhere.
struct PageToolbar: ViewModifier {
    let showsHome: Bool
    let home: () -> Void
    @Environment(\.orbitTheme) private var theme
    private let keyboard = KeyboardState.shared

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if showsHome {
                        Button("Home", systemImage: "house", action: home)
                            .labelStyle(.iconOnly)
                            .tint(theme.primary)
                    }
                    if keyboard.isVisible {
                        DismissKeyboardButton()
                    }
                }
                .prefersVerticalBar()
            }
            .scrollDismissesKeyboard(.interactively)
    }
}

/// The bar of a mini-app. Its Back follows the history of a web app, so it replaces the system's.
struct MiniAppToolbar<Title: View, Actions: View>: ViewModifier {
    let canGoBack: Bool
    let back: () -> Void
    let home: () -> Void
    @ViewBuilder var title: Title
    @ViewBuilder var actions: Actions
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    private let keyboard = KeyboardState.shared

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    if canGoBack {
                        Button("Back", systemImage: "chevron.backward", action: back)
                            .labelStyle(.iconOnly)
                            .tint(theme.primary)
                    }
                    Button("Home", systemImage: "house", action: home)
                        .labelStyle(.iconOnly)
                        .tint(theme.primary)
                }
                .prefersVerticalBar()
                if !hasSystemColumn {
                    ToolbarItem(placement: .principal) { title }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    actions
                    if keyboard.isVisible {
                        DismissKeyboardButton()
                    }
                }
                .prefersVerticalBar()
            }
            .scrollDismissesKeyboard(.interactively)
    }
}

struct SheetHomeItems: ToolbarContent {
    let home: () -> Void
    let keyboardVisible: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Home", systemImage: "house", action: home)
                .labelStyle(.iconOnly)
                .tint(theme.primary)
            if keyboardVisible {
                DismissKeyboardButton()
            }
        }
    }
}

// iOS has no API that tells an iPhone Duo apart: Orbit matches its hardware identifier and the simulator's name.
enum SystemBar {
    private static let seenKey = "orbit.systemBarSeen"

    static var isDuo: Bool {
        isDuoHardware || UserDefaults.standard.bool(forKey: seenKey)
    }

    static var isDuoHardware: Bool {
        ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?.contains("Duo") == true
            || DeviceInfo.duoIdentifiers.contains(DeviceInfo.hardwareIdentifier)
    }

    static func columnSeen() {
        UserDefaults.standard.set(true, forKey: seenKey)
    }

    static func resetDetection() {
        UserDefaults.standard.removeObject(forKey: seenKey)
    }
}
