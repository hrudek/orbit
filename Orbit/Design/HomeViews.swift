import SwiftUI

/// What home can do; the shell owns the state behind it.
struct HomeActions {
    let openDrawer: () -> Void
    let open: (OrbitDestination) -> Void
    let newMiniApp: () -> Void
    /// Sends the prompt to the AI flow.
    let submit: () -> Void
}

/// A suggestion under the prompt. A chip with an instruction prefills the field; one without starts a new mini-app.
struct PromptSuggestion: Identifiable {
    let title: String
    let symbol: String
    var instruction: String?

    var id: String { title }

    static let bergsee = [
        PromptSuggestion(title: "New mini-app", symbol: "plus"),
        PromptSuggestion(title: "How did I sleep?", symbol: "moon.stars", instruction: "Show how I slept this week"),
        PromptSuggestion(title: "Steps today", symbol: "figure.walk", instruction: "Show my steps today with a ring toward my goal"),
    ]

    static let horizon = [
        PromptSuggestion(title: "How did I sleep?", symbol: "moon.stars", instruction: "Show how I slept this week"),
        PromptSuggestion(title: "Build a mini-app", symbol: "sparkles"),
    ]
}

/// Home in the selected design: no widget cards, only the clock, the prompt and the way into apps.
struct OrbitHome: View {
    let design: OrbitDesign
    /// The inner (unfolded) display, where the sidebar or rail sits beside home.
    let wide: Bool
    let apps: [MiniAppManifest]
    @Binding var prompt: String
    let needsAttention: Bool
    let actions: HomeActions

    var body: some View {
        switch design {
        case .bergsee:
            BergseeHome(wide: wide, apps: apps, prompt: $prompt, needsAttention: needsAttention, actions: actions)
        case .horizon:
            HorizonHome(wide: wide, apps: apps, prompt: $prompt, needsAttention: needsAttention, actions: actions)
        }
    }
}

// MARK: - E · Bergsee

private struct BergseeHome: View {
    let wide: Bool
    let apps: [MiniAppManifest]
    @Binding var prompt: String
    let needsAttention: Bool
    let actions: HomeActions
    @FocusState private var focused: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(spacing: 0) {
                HStack {
                    if !wide {
                        OrbitButton(needsAttention: needsAttention, action: actions.openDrawer)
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
                OrbitDock(apps: Array(apps.prefix(4)), openApps: { actions.open(.apps) }, open: { actions.open(.miniApp($0)) })
                    .padding(.bottom, 6)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
        }
    }

    private func choose(_ suggestion: PromptSuggestion) {
        if let instruction = suggestion.instruction {
            prompt = instruction
            focused = true
        } else {
            actions.newMiniApp()
        }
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

/// The dock: the Apps launcher, then the first mini-apps.
private struct OrbitDock: View {
    let apps: [MiniAppManifest]
    let openApps: () -> Void
    let open: (String) -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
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
            ForEach(apps) { app in
                Button { open(app.id) } label: {
                    OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.name)
            }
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
    let actions: HomeActions
    @FocusState private var focused: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    if !wide {
                        OrbitButton(needsAttention: needsAttention, action: actions.openDrawer)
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
                OrbitArc(apps: apps, openApps: { actions.open(.apps) }, open: { actions.open(.miniApp($0)) },
                         newMiniApp: actions.newMiniApp)
                    .frame(maxWidth: 560)
                    .frame(height: wide ? 210 : 200)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        ForEach(PromptSuggestion.horizon) { suggestion in
                            Button {
                                if let instruction = suggestion.instruction {
                                    prompt = instruction
                                    focused = true
                                } else {
                                    actions.newMiniApp()
                                }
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
        let items = [Item.apps] + apps.prefix(5).map(Item.app) + [.new]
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
                    .background(Color(hex: theme.night ? 0x2B2C44 : 0x2E2D45), in: Circle())
            }
        case .app(let app):
            moon(title: app.name, action: { open(app.id) }) {
                OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 46)
            }
        case .new:
            moon(title: "New", action: newMiniApp) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(theme.primary)
                    .frame(width: 44, height: 44)
                    .overlay { Circle().strokeBorder(theme.primary.opacity(0.4), lineWidth: 1) }
            }
        }
    }

    private func moon<Icon: View>(title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                icon()
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                    .frame(maxWidth: 76)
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
