import SwiftUI

struct HomeActions {
    let openDrawer: () -> Void
    let open: (OrbitDestination) -> Void
    let launch: (LauncherApp) -> Void
    let submit: () -> Void
    let connectExecutor: () -> Void
    let unpinFromDock: (PinRef) -> Void
    let openMachine: (FleetMachine) -> Void
}

struct OrbitHome: View {
    let wide: Bool
    let apps: [MiniAppManifest]
    let dockApps: [LauncherApp]
    @Binding var prompt: String
    let promptBusy: Bool
    let needsAttention: Bool
    let drawerOpen: Bool
    let sidebarVisible: Bool
    let executorConnected: Bool
    let fleet: FleetModel
    let machineOpen: Bool
    let actions: HomeActions

    var body: some View {
        let chrome = HomeChrome(drawerOpen: drawerOpen, showsOrbitButton: !sidebarVisible,
                                showsExecutorHint: apps.isEmpty && !executorConnected, dockApps: dockApps)
        BergseeHome(wide: wide, prompt: $prompt, promptBusy: promptBusy, needsAttention: needsAttention, chrome: chrome, fleet: fleet,
                    machineOpen: machineOpen, actions: actions)
            .ignoresSafeArea(.keyboard)
    }
}

private struct HomeChrome {
    let drawerOpen: Bool
    let showsOrbitButton: Bool
    let showsExecutorHint: Bool
    let dockApps: [LauncherApp]
}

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

private struct BergseeHome: View {
    let wide: Bool
    @Binding var prompt: String
    let promptBusy: Bool
    let needsAttention: Bool
    let chrome: HomeChrome
    let fleet: FleetModel
    let machineOpen: Bool
    let actions: HomeActions
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var menuFocused: Bool
    @Environment(\.orbitTheme) private var theme

    private var showsFleet: Bool { fleet.fleet != nil }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: showsFleet && !chrome.showsOrbitButton ? 0 : 44)
                if showsFleet {
                    // A drag that opens the drawer can end on a tile.
                    FleetDashboard(model: fleet, machineOpen: machineOpen) { if !chrome.drawerOpen { actions.openMachine($0) } }
                        .padding(.horizontal, -20)
                        .hidesWithKeyboard()
                } else {
                    Spacer(minLength: 8)
                        .frame(maxHeight: wide ? 70 : 28)
                    ClockText(date: timeline.date, size: wide ? 108 : 88)
                    Text(timeline.date, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.headline)
                        .foregroundStyle(theme.primary)
                }
                PromptField(placeholder: "Ask, tell, or build anything", text: $prompt, focused: $focused, busy: promptBusy,
                            submit: actions.submit)
                    .frame(maxWidth: 520)
                    .keyboardLiftField()
                    .padding(.top, showsFleet ? 0 : 22)
                    .padding(.bottom, showsFleet ? 12 : 0)
                if !showsFleet { Spacer(minLength: 16) }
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

    private func tracked(_ time: String) -> AttributedString {
        var text = AttributedString(time)
        if let last = text.characters.indices.last {
            text[text.startIndex..<last].tracking = theme.clockTracking(size)
        }
        return text
    }
}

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
            TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(theme.secondary))
                .focused(focused)
                .submitLabel(.go)
                .onSubmit(submit)
                .foregroundStyle(theme.primary)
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
        .frame(height: 54)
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

private struct OrbitDock: View {
    let apps: [LauncherApp]
    let openApps: () -> Void
    let open: (LauncherApp) -> Void
    let unpin: (PinRef) -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            dock(icon: 52, badge: 18, spacing: OrbitSpacing.s, inset: 10)
            dock(icon: OrbitSpacing.minTarget, badge: 16, spacing: OrbitSpacing.xs, inset: OrbitSpacing.xs)
        }
    }

    private func dock(icon: CGFloat, badge: CGFloat, spacing: CGFloat, inset: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(apps) { app in
                Button { open(app) } label: {
                    OrbitAppIcon(symbol: app.icon, tint: app.tintColor, size: icon, artwork: app.artwork,
                                 badge: app.badge, badgeSize: badge)
                        .miniAppZoomSource(app.destination)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.accessibilityName)
                .unpinMenu(for: app, from: .dock) { unpin(app.ref) }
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
