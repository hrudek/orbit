import SwiftUI

/// What home can do; the shell owns the state behind it.
struct HomeActions {
    let openDrawer: () -> Void
    let open: (OrbitDestination) -> Void
    /// A dock icon: a mini-app's window, or the app a shortcut opens.
    let launch: (LauncherApp) -> Void
    let newMiniApp: () -> Void
    /// Sends the prompt to the AI flow.
    let submit: () -> Void
    /// Opens Settings › Executor.
    let connectExecutor: () -> Void
    /// Long-press on a dock icon.
    let unpinFromDock: (PinRef) -> Void
}

/// Home: no widget cards, only the clock, the prompt and the way into apps.
struct OrbitHome: View {
    /// The inner (unfolded) display, where the sidebar sits beside home.
    let wide: Bool
    let apps: [MiniAppManifest]
    /// The mini-apps and shortcuts pinned to the dock, in pin order.
    let dockApps: [LauncherApp]
    @Binding var prompt: String
    /// The last prompt is still being read: the next one waits in the field.
    let promptBusy: Bool
    let needsAttention: Bool
    /// The drawer covers home: the menu button hides so it doesn't peek out beside it.
    let drawerOpen: Bool
    /// The sidebar sits beside home (inner display, not collapsed): no Orbit button then.
    let sidebarVisible: Bool
    let executorConnected: Bool
    let actions: HomeActions

    var body: some View {
        let chrome = HomeChrome(drawerOpen: drawerOpen, showsOrbitButton: !sidebarVisible,
                                showsExecutorHint: apps.isEmpty && !executorConnected, dockApps: dockApps)
        BergseeHome(wide: wide, prompt: $prompt, promptBusy: promptBusy, needsAttention: needsAttention, chrome: chrome, actions: actions)
            // The keyboard slides over home instead of squeezing it: the clock keeps its size and place, the dock
            // fades out, and only a prompt the keyboard would cover moves up (`liftsAboveKeyboard`).
            .ignoresSafeArea(.keyboard)
    }
}

/// What home shows around the clock and the prompt.
private struct HomeChrome {
    let drawerOpen: Bool
    let showsOrbitButton: Bool
    /// A fresh install: no mini-apps and Executor not connected.
    let showsExecutorHint: Bool
    let dockApps: [LauncherApp]
}

/// The one hint on an empty home: where mini-apps come from.
private struct ExecutorHint: View {
    let action: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Button(action: action) {
            Label("Connect Executor to sync your apps", systemImage: "arrow.triangle.2.circlepath")
                .font(.footnote)
                .foregroundStyle(theme.primary)
                .labelStyle(ChipLabelStyle(tint: theme.accent))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .orbitSurface(.panel, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bergsee

private struct BergseeHome: View {
    let wide: Bool
    @Binding var prompt: String
    let promptBusy: Bool
    let needsAttention: Bool
    let chrome: HomeChrome
    let actions: HomeActions
    @FocusState private var focused: Bool
    /// VoiceOver returns to Menu when the drawer closes.
    @AccessibilityFocusState private var menuFocused: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: 44)
                Spacer(minLength: 8)
                    .frame(maxHeight: wide ? 70 : 28)
                ClockText(date: timeline.date, size: wide ? 108 : 88)
                Text(timeline.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.headline)
                    .foregroundStyle(theme.primary)
                PromptField(placeholder: "Ask, tell, or build anything", text: $prompt, focused: $focused, busy: promptBusy,
                            submit: actions.submit)
                    .frame(maxWidth: 520)
                    .keyboardLiftField()
                    .padding(.top, 22)
                Spacer(minLength: 16)
                if chrome.showsExecutorHint {
                    ExecutorHint(action: actions.connectExecutor)
                        .padding(.bottom, 12)
                        .hidesWithKeyboard()
                }
                OrbitDock(apps: chrome.dockApps, openApps: { actions.open(.apps) }, open: actions.launch,
                          unpin: actions.unpinFromDock)
                    .padding(.bottom, 6)
                    .hidesWithKeyboard()
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .dismissesKeyboardOnBackgroundTap { focused = false }
            .liftsAboveKeyboard()
            // Outside the lift: the menu button stays pinned in its corner while the content moves up.
            .overlay(alignment: .topLeading) {
                if chrome.showsOrbitButton {
                    OrbitButton(needsAttention: needsAttention, action: actions.openDrawer)
                        .opacity(chrome.drawerOpen ? 0 : 1)
                        .accessibilityHidden(chrome.drawerOpen)
                        .accessibilityFocused($menuFocused)
                        .frame(height: 44)
                        .padding(.leading, 20)
                }
            }
            .onChange(of: chrome.drawerOpen) { _, open in
                if !open { menuFocused = true }
            }
        }
    }
}

private struct ClockText: View {
    let date: Date
    let size: CGFloat
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Text(tracked(date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())))
            .font(theme.clockFont(size))
            .monospacedDigit()
            .foregroundStyle(theme.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .shadow(color: theme.night ? .black.opacity(0.25) : .white.opacity(0.25), radius: 12)
    }

    /// The tight tracking goes between the digits only: `.tracking` also pulls in the space after the last one,
    /// which then draws past the text's edge and gets clipped.
    private func tracked(_ time: String) -> AttributedString {
        var text = AttributedString(time)
        if let last = text.characters.indices.last {
            text[text.startIndex..<last].tracking = theme.clockTracking(size)
        }
        return text
    }
}

/// The big field under the clock: ✦, placeholder, and send once there is text.
private struct PromptField: View {
    let placeholder: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let busy: Bool
    let submit: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.accent)
            TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(theme.secondary), axis: .vertical)
                .lineLimit(1...2)
                .focused(focused)
                .submitLabel(.go)
                .foregroundStyle(theme.primary)
                .onChange(of: text) { _, new in
                    // A vertical field inserts Return as a line break instead of submitting.
                    guard new.hasSuffix("\n") else { return }
                    text.removeLast()
                    submit()
                }
            if busy {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                    .accessibilityLabel("Working. Tap the status at the top to open the chat.")
            } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(theme.onAccent)
                        .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                        .background(theme.accent, in: Circle())
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .frame(minHeight: 54)
        .orbitSurface(.field, radius: theme.fieldRadius)
        .shadow(color: theme.accent.opacity(theme.night ? 0.3 : 0.22), radius: 22)
    }
}

private struct ChipLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
                .foregroundStyle(tint)
                .imageScale(.small)
            configuration.title
        }
    }
}

/// The dock: the apps pinned to it, then, set apart by a faint divider, the Apps launcher on the right.
private struct OrbitDock: View {
    let apps: [LauncherApp]
    let openApps: () -> Void
    let open: (LauncherApp) -> Void
    let unpin: (PinRef) -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        // A full dock is about 390 pt wide with its margins; narrow phones get smaller icons instead of clipping.
        ViewThatFits(in: .horizontal) {
            dock(icon: 52, spacing: OrbitSpacing.s, inset: 10)
            dock(icon: OrbitSpacing.minTarget, spacing: OrbitSpacing.xs, inset: OrbitSpacing.xs)
        }
    }

    private func dock(icon: CGFloat, spacing: CGFloat, inset: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(apps) { app in
                Button { open(app) } label: {
                    OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: icon, artwork: app.artwork)
                        .miniAppZoomSource(app.destination)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.name)
                .unpinMenu(from: .dock) { unpin(app.ref) }
            }
            if !apps.isEmpty {
                Capsule()
                    .fill(theme.night ? Color.white.opacity(0.18) : theme.primary.opacity(0.14))
                    .frame(width: 1, height: icon * 0.6)
                    .padding(.horizontal, OrbitSpacing.xxs)
                    .accessibilityHidden(true)
            }
            Button(action: openApps) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: icon * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: icon, height: icon)
                    .background(Color(hex: theme.night ? 0x2D2F5E : 0x3A3560).gradient,
                                in: RoundedRectangle(cornerRadius: icon * 0.27, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Apps")
        }
        .padding(inset)
        .orbitSurface(.panel, radius: theme.dockRadius)
    }
}
