import SwiftUI

/// A standalone app window over the wallpaper: a header with close, icon, name and status line, the
/// window's own actions (Edit, More), and its content on a nearly opaque surface tinted by the app's color.
/// Mini-apps, Apps, Settings and the settings pages all open in one.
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
        if theme.isGlass {
            // E: close on the left, actions on the right, then icon and title.
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    closeButton
                    Spacer()
                    actions
                }
                titleRow
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
        } else {
            // F: icon and title on the left, actions and close on the right.
            HStack(spacing: 8) {
                titleRow
                Spacer(minLength: 4)
                actions
                closeButton
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)
        }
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

/// The iPhone Duo's right system column: apps can only place system toolbar items there. Orbit puts
/// exactly two symbol-only items in it, Back first and then "+" (new mini-app). Where there is no column
/// (other iPhones) the navigation bar stays hidden, since windows carry their own Close.
/// The iPhone Duo's system column: back, then +, and while typing the item that hides the keyboard. Nothing else.
/// Without the column the same item sits above the keyboard.
struct SystemColumnToolbar: ViewModifier {
    let visible: Bool
    let canGoBack: Bool
    let back: () -> Void
    let newMiniApp: () -> Void
    private let keyboard = KeyboardState.shared

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar(visible ? .visible : .hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                if visible {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Back", systemImage: "chevron.backward", action: back)
                            .labelStyle(.iconOnly)
                            .disabled(!canGoBack)
                        Button("New mini-app", systemImage: "plus", action: newMiniApp)
                            .labelStyle(.iconOnly)
                        if keyboard.isVisible {
                            DismissKeyboardButton()
                        }
                    }
                } else {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        DismissKeyboardButton()
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
    }
}
