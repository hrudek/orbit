import SwiftUI

struct OrbitWindow<Actions: View, Content: View>: View {
    let title: String
    var subtitle: String?
    let icon: Icon
    var tint: Color?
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
            LinearGradient(colors: [(tint ?? theme.accent).opacity(theme.night ? 0.28 : 0.18), .clear],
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
        HStack(spacing: 8) {
            if closeIsBack {
                closeButton
                    .padding(.trailing, 4)
            }
            titleRow
            Spacer(minLength: 4)
            actions
            if !closeIsBack {
                closeButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var titleRow: some View {
        HStack(spacing: 12) {
            switch icon {
            case .app(let symbol, let tint):
                OrbitAppIcon(symbol: symbol, tint: tint, size: 40)
            case .system(let symbol):
                OrbitSystemIcon(symbol: symbol, size: 40)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.title2.bold())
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

struct SheetHomeItems: ToolbarContent {
    let home: () -> Void
    let keyboardVisible: Bool

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Home", systemImage: "house", action: home)
                .labelStyle(.iconOnly)
            if keyboardVisible {
                DismissKeyboardButton()
            }
        }
    }
}

extension SystemColumnToolbar where Leading == EmptyView {
    init(visible: Bool, canGoHome: Bool, canGoBack: Bool, back: @escaping () -> Void, home: @escaping () -> Void) {
        self.init(visible: visible, canGoHome: canGoHome, canGoBack: canGoBack, back: back, home: home,
                  leading: { EmptyView() })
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
