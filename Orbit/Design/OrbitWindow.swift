import SwiftUI

/// A standalone app window over the wallpaper: a header with close, icon, name and status line, the
/// window's own actions (Edit, More), and its content on a nearly opaque surface tinted by the app's color.
/// Apps, Settings and the settings pages open in one; mini-apps open full screen (`MiniAppScreen`).
struct OrbitWindow<Actions: View, Content: View>: View {
    let title: String
    var subtitle: String?
    let icon: Icon
    var tint: Color?
    /// "Close" (xmark) at the top of the stack, "Back" (chevron) on top of another window.
    var closeIsBack = false
    let close: () -> Void
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content
    @Environment(\.orbitTheme) private var theme

    enum Icon {
        case app(symbol: String, tint: Color)
        case system(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(alignment: .top) {
            LinearGradient(colors: [(tint ?? theme.accent).opacity(theme.isGlass ? (theme.night ? 0.28 : 0.18) : 0.07), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 220)
                .allowsHitTesting(false)
        }
        .clipShape(.rect(cornerRadius: theme.windowRadius, style: .continuous))
        .orbitSurface(.window, radius: theme.windowRadius)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }

    @ViewBuilder private var header: some View {
        // One row: icon and title on the left, the window's actions and close on the right. In E a back chevron
        // stays on the left, before the icon, where back always is.
        HStack(spacing: 8) {
            if theme.isGlass && closeIsBack {
                closeButton
                    .padding(.trailing, 4)
            }
            titleRow
            Spacer(minLength: 4)
            actions
            if !(theme.isGlass && closeIsBack) {
                closeButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, theme.isGlass ? 14 : 16)
        .padding(.bottom, theme.isGlass ? 10 : 12)
    }

    private var titleRow: some View {
        HStack(spacing: 12) {
            switch icon {
            case .app(let symbol, let tint):
                OrbitAppIcon(symbol: symbol, tint: tint, size: theme.isGlass ? 40 : 36)
            case .system(let symbol):
                OrbitSystemIcon(symbol: symbol, size: theme.isGlass ? 40 : 36)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(theme.isGlass ? .title2.bold() : .title3.weight(.semibold))
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: closeIsBack ? "chevron.backward" : "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.primary)
                .frame(width: 32, height: 32)
                .background(theme.rowFill, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(closeIsBack ? "Back" : "Close")
    }
}

extension OrbitWindow where Actions == EmptyView {
    init(title: String, subtitle: String? = nil, icon: Icon, tint: Color? = nil, closeIsBack: Bool = false,
         close: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, icon: icon, tint: tint, closeIsBack: closeIsBack, close: close,
                  actions: { EmptyView() }, content: content)
    }
}

/// The capsule "✦ Edit" button windows show for a change by AI.
struct OrbitEditButton: View {
    let action: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Button(action: action) {
            Label("Edit", systemImage: "sparkles")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(theme.accent.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The round "More" (ellipsis) label for a window's menu.
struct OrbitMoreLabel: View {
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.footnote.weight(.bold))
            .foregroundStyle(theme.primary)
            .frame(width: 32, height: 32)
            .background(theme.rowFill, in: Circle())
            .accessibilityLabel("More")
    }
}

/// The iPhone Duo's system bar: the right column on the inner display, a top bar on the cover display. Apps can
/// only place system toolbar items there. Orbit puts at most three symbol-only items in it: Home while a window is
/// pushed, Back next to it only when it does something else (pops to another window, or steps back inside a web
/// app), and while typing the item that hides the keyboard. A full-screen mini-app puts its own actions
/// (`leading`) before Home, in place of its header bar. Nothing else. Where there is no system bar (other iPhones)
/// the navigation bar stays hidden, since windows carry their own Close, and there is no hide-keyboard item: a tap
/// on the empty surface or a scroll hides the keyboard.
struct SystemColumnToolbar<Leading: View>: ViewModifier {
    let visible: Bool
    let canGoHome: Bool
    let canGoBack: Bool
    let back: () -> Void
    let home: () -> Void
    @ViewBuilder var leading: Leading
    private let keyboard = KeyboardState.shared

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar(visible ? .visible : .hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                if visible && (canGoHome || keyboard.isVisible) {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        leading
                        if canGoHome {
                            Button("Home", systemImage: "house", action: home)
                                .labelStyle(.iconOnly)
                        }
                        if canGoHome && canGoBack {
                            Button("Back", systemImage: "chevron.backward", action: back)
                                .labelStyle(.iconOnly)
                        }
                        if keyboard.isVisible {
                            DismissKeyboardButton()
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
    }
}

extension SystemColumnToolbar where Leading == EmptyView {
    init(visible: Bool, canGoHome: Bool, canGoBack: Bool, back: @escaping () -> Void, home: @escaping () -> Void) {
        self.init(visible: visible, canGoHome: canGoHome, canGoBack: canGoBack, back: back, home: home,
                  leading: { EmptyView() })
    }
}

/// Whether this iPhone is an iPhone Duo, whose system bar hosts `.topBarTrailing` items on every display and in
/// every orientation: a column on the inner display, a top bar on the cover display. iOS has no API for it, so
/// Orbit knows the Duo's hardware identifier, the Duo simulator says so by name, and any other device counts once
/// its inner display's column has been seen.
enum SystemBar {
    private static let seenKey = "orbit.systemBarSeen"

    static var isDuo: Bool {
        isDuoHardware || UserDefaults.standard.bool(forKey: seenKey)
    }

    /// Detected from the hardware itself, so there is nothing to reset.
    static var isDuoHardware: Bool {
        ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?.contains("Duo") == true
            || DeviceInfo.duoIdentifiers.contains(DeviceInfo.hardwareIdentifier)
    }

    /// Called when the layout finds the inner display's column; remembered for the cover display and later launches.
    static func columnSeen() {
        UserDefaults.standard.set(true, forKey: seenKey)
    }

    /// Forgets the seen column, for example one restored from another iPhone's backup.
    static func resetDetection() {
        UserDefaults.standard.removeObject(forKey: seenKey)
    }
}
