import SwiftUI

/// What home can do; the shell owns the state behind it.
struct HomeActions {
    let openDrawer: () -> Void
    let open: (OrbitDestination) -> Void
    let newMiniApp: () -> Void
    /// Sends the prompt to the AI flow.
    let submit: () -> Void
    /// Opens Settings › Executor.
    let connectExecutor: () -> Void
    /// Long-press on a dock or arc icon.
    let unpinFromDock: (String) -> Void
}

/// Home in the selected design: no widget cards, only the clock, the prompt and the way into apps.
struct OrbitHome: View {
    let design: OrbitDesign
    /// The inner (unfolded) display, where the sidebar or rail sits beside home.
    let wide: Bool
    let apps: [MiniAppManifest]
    /// The mini-apps pinned to the dock (E) or the orbit arc (F), in pin order.
    let dockApps: [MiniAppManifest]
    @Binding var prompt: String
    let needsAttention: Bool
    /// The drawer covers home: the Orbit button hides so it doesn't peek out beside it.
    let drawerOpen: Bool
    /// The sidebar or rail sits beside home (inner display, not collapsed): no Orbit button then.
    let sidebarVisible: Bool
    let executorConnected: Bool
    let actions: HomeActions

    var body: some View {
        let chrome = HomeChrome(drawerOpen: drawerOpen, showsOrbitButton: !sidebarVisible,
                                showsExecutorHint: apps.isEmpty && !executorConnected, dockApps: dockApps)
        switch design {
        case .bergsee:
            BergseeHome(wide: wide, apps: apps, prompt: $prompt, needsAttention: needsAttention, chrome: chrome, actions: actions)
        case .horizon:
            HorizonHome(wide: wide, apps: apps, prompt: $prompt, needsAttention: needsAttention, chrome: chrome, actions: actions)
        }
    }
}

/// What both homes show around the clock and the prompt.
private struct HomeChrome {
    let drawerOpen: Bool
    let showsOrbitButton: Bool
    /// A fresh install: no mini-apps and Executor not connected.
    let showsExecutorHint: Bool
    let dockApps: [MiniAppManifest]
}

extension HomeActions {
    /// A chip opens the mini-app it asks for when there is one, else prefills its instruction or starts a new mini-app.
    @MainActor func choose(_ suggestion: PromptSuggestion, apps: [MiniAppManifest], prompt: Binding<String>,
                           focus: () -> Void) {
        if let app = suggestion.existingApp(in: apps) {
            open(.miniApp(app.id))
        } else if let instruction = suggestion.instruction {
            prompt.wrappedValue = instruction
            focus()
        } else {
            newMiniApp()
        }
    }
}

/// The one hint on an empty home: where mini-apps come from.
private struct ExecutorHint: View {
    let action: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Button(action: action) {
            Label("Connect Executor to sync your mini-apps", systemImage: "arrow.triangle.2.circlepath")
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

// MARK: - E · Bergsee

private struct BergseeHome: View {
    let wide: Bool
    let apps: [MiniAppManifest]
    @Binding var prompt: String
    let needsAttention: Bool
    let chrome: HomeChrome
    let actions: HomeActions
    @FocusState private var focused: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(spacing: 0) {
                HStack {
                    if chrome.showsOrbitButton {
                        OrbitButton(needsAttention: needsAttention, action: actions.openDrawer)
                            .opacity(chrome.drawerOpen ? 0 : 1)
                            .accessibilityHidden(chrome.drawerOpen)
                    }
                    Spacer()
                }
                .frame(height: 44)
                Spacer(minLength: 8)
                    .frame(maxHeight: wide ? 70 : 28)
                ClockText(date: timeline.date, size: wide ? 108 : 88)
                Text(timeline.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.headline)
                    .foregroundStyle(theme.primary)
                PromptField(placeholder: "Ask, tell, or build anything", text: $prompt, focused: $focused, submit: actions.submit)
                    .frame(maxWidth: 520)
                    .padding(.top, 22)
                SuggestionChips(suggestions: PromptSuggestion.bergsee) { suggestion in
                    choose(suggestion)
                }
                .frame(maxWidth: 520)
                .padding(.top, 14)
                Spacer(minLength: 16)
                if chrome.showsExecutorHint {
                    ExecutorHint(action: actions.connectExecutor)
                        .padding(.bottom, 12)
                }
                OrbitDock(apps: chrome.dockApps, openApps: { actions.open(.apps) }, open: { actions.open(.miniApp($0)) },
                          unpin: actions.unpinFromDock)
                    .padding(.bottom, 6)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .dismissesKeyboardOnBackgroundTap { focused = false }
        }
    }

    private func choose(_ suggestion: PromptSuggestion) {
        actions.choose(suggestion, apps: apps, prompt: $prompt) { focused = true }
    }
}

private struct ClockText: View {
    let date: Date
    let size: CGFloat
    var alignment: TextAlignment = .center
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Text(date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
            .font(theme.clockFont(size))
            .tracking(theme.clockTracking(size))
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .foregroundStyle(theme.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .shadow(color: theme.night ? .black.opacity(0.25) : .white.opacity(0.25), radius: 12)
    }
}

/// The big field under the clock: ✦, placeholder, and send once there is text.
private struct PromptField: View {
    let placeholder: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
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
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(theme.onAccent)
                        .frame(width: 30, height: 30)
                        .background(theme.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(height: 54)
        .orbitSurface(.field, radius: theme.fieldRadius)
        .shadow(color: theme.accent.opacity(theme.night ? 0.3 : 0.22), radius: 22)
    }
}

private struct SuggestionChips: View {
    let suggestions: [PromptSuggestion]
    let choose: (PromptSuggestion) -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(suggestions) { suggestion in
                Button {
                    choose(suggestion)
                } label: {
                    Label(suggestion.title, systemImage: suggestion.symbol)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.primary)
                        .labelStyle(ChipLabelStyle(tint: theme.accent))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .orbitSurface(.panel, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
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

/// The dock: the mini-apps pinned to it, then, set apart by a faint divider, the Apps launcher on the right.
private struct OrbitDock: View {
    let apps: [MiniAppManifest]
    let openApps: () -> Void
    let open: (String) -> Void
    let unpin: (String) -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            ForEach(apps) { app in
                Button { open(app.id) } label: {
                    OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.name)
                .unpinMenu(from: .dock) { unpin(app.id) }
            }
            if !apps.isEmpty {
                Capsule()
                    .fill(theme.night ? Color.white.opacity(0.18) : theme.primary.opacity(0.14))
                    .frame(width: 1, height: 32)
                    .padding(.horizontal, 4)
                    .accessibilityHidden(true)
            }
            Button(action: openApps) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Color(hex: theme.night ? 0x2D2F5E : 0x3A3560).gradient,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Apps")
        }
        .padding(10)
        .orbitSurface(.panel, radius: theme.dockRadius)
    }
}

// MARK: - F · Horizon

private struct HorizonHome: View {
    let wide: Bool
    let apps: [MiniAppManifest]
    @Binding var prompt: String
    let needsAttention: Bool
    let chrome: HomeChrome
    let actions: HomeActions
    @FocusState private var focused: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    if chrome.showsOrbitButton {
                        OrbitButton(needsAttention: needsAttention, action: actions.openDrawer)
                            .opacity(chrome.drawerOpen ? 0 : 1)
                            .accessibilityHidden(chrome.drawerOpen)
                    }
                }
                .frame(height: 44)
                Text(timeline.date.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.6)
                    .foregroundStyle(theme.secondary)
                    .padding(.top, wide ? 0 : 8)
                ClockText(date: timeline.date, size: wide ? 110 : 92, alignment: .leading)
                    .padding(.leading, -4)
                Spacer(minLength: 12)
                OrbitArc(apps: chrome.dockApps, openApps: { actions.open(.apps) }, open: { actions.open(.miniApp($0)) },
                         newMiniApp: actions.newMiniApp, unpin: actions.unpinFromDock)
                    .frame(maxWidth: 560)
                    .frame(height: wide ? 210 : 200)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    if chrome.showsExecutorHint {
                        ExecutorHint(action: actions.connectExecutor)
                    }
                    HStack(spacing: 8) {
                        ForEach(PromptSuggestion.horizon) { suggestion in
                            Button {
                                actions.choose(suggestion, apps: apps, prompt: $prompt) { focused = true }
                            } label: {
                                Text(suggestion.title)
                                    .font(.footnote)
                                    .foregroundStyle(theme.primary)
                                    .padding(.horizontal, 12)
                                    .frame(height: 30)
                                    .orbitSurface(.panel, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HorizonPromptBar(text: $prompt, focused: $focused, submit: actions.submit)
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
            }
            .padding(.horizontal, wide ? 40 : 20)
            .dismissesKeyboardOnBackgroundTap { focused = false }
        }
    }
}

private struct HorizonPromptBar: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let submit: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            TextField("What do you want to do?", text: $text,
                      prompt: Text("What do you want to do?").foregroundStyle(theme.secondary))
                .focused(focused)
                .submitLabel(.go)
                .onSubmit(submit)
                .foregroundStyle(theme.primary)
            Button(action: submit) {
                Image(systemName: "sparkles")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(theme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send")
        }
        .padding(.leading, 18)
        .padding(.trailing, 7)
        .frame(height: 52)
        .orbitSurface(.field, in: Capsule())
    }
}

/// Mini-apps as moons on an orbit: Apps, the mini-apps, then New, spread along the upper half of an ellipse.
private struct OrbitArc: View {
    let apps: [MiniAppManifest]
    let openApps: () -> Void
    let open: (String) -> Void
    let newMiniApp: () -> Void
    let unpin: (String) -> Void
    @Environment(\.orbitTheme) private var theme

    private enum Item: Identifiable {
        case apps, app(MiniAppManifest), new

        var id: String {
            switch self {
            case .apps: "apps"
            case .app(let app): "app-\(app.id)"
            case .new: "new"
            }
        }
    }

    var body: some View {
        let items = [Item.apps] + apps.prefix(AppPins.dockLimit).map(Item.app) + [.new]
        GeometryReader { geometry in
            let size = geometry.size
            let rx = size.width * 0.46, ry = size.height * 0.62
            let center = CGPoint(x: size.width / 2, y: size.height * 0.86)
            ZStack {
                Ellipse()
                    .trim(from: 0.5, to: 1)
                    .stroke(theme.primary.opacity(theme.night ? 0.28 : 0.22), lineWidth: 1)
                    .frame(width: rx * 2, height: ry * 2)
                    .position(center)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let t = items.count == 1 ? 0.5 : Double(index) / Double(items.count - 1)
                    let angle = Double.pi * (0.9 - 0.8 * t)
                    view(for: item)
                        .position(x: center.x + rx * cos(angle), y: center.y - ry * sin(angle) + 12)
                }
            }
        }
    }

    @ViewBuilder private func view(for item: Item) -> some View {
        switch item {
        case .apps:
            moon(title: "Apps", action: openApps) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Color(hex: theme.night ? 0x3A3C66 : 0x2E2D45), in: Circle())
                    // A light edge keeps the dark moon apart from the planet and its ring on night wallpapers.
                    .overlay { Circle().strokeBorder(.white.opacity(theme.night ? 0.35 : 0), lineWidth: 1) }
            }
        case .app(let app):
            moon(title: app.name, action: { open(app.id) }) {
                OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 46)
            }
            .unpinMenu(from: .dock) { unpin(app.id) }
        case .new:
            moon(title: "New", action: newMiniApp) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(theme.primary)
                    .frame(width: 46, height: 46)
                    // A solid backing: the outline alone got lost on the ring of the Orbit wallpaper.
                    .orbitSurface(.panel, in: Circle())
            }
        }
    }

    private func moon<Icon: View>(title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                icon()
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                    .frame(maxWidth: 76)
                    .shadow(color: theme.night ? .black.opacity(0.9) : .white.opacity(0.8), radius: 3)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Lays out views in rows, centered, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}
