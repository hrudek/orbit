import SwiftUI

/// The user's machines on home: a title with a summary and a tile per machine.
struct FleetDashboard: View {
    let model: FleetModel
    /// Whether the sheet of a machine is open.
    let machineOpen: Bool
    let open: (FleetMachine) -> Void
    @State private var order: [FleetMachine.ID] = []
    @State private var scrolling = false
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let bottomFade: CGFloat = 44

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            if let fleet = model.fleet {
                let now = max(timeline.date, .now)
                let stale = model.isStale(at: now)
                ScrollView {
                    VStack(alignment: .leading, spacing: OrbitSpacing.s) {
                        FleetHeading(fleet: fleet, stale: stale, now: now)
                        LazyVGrid(columns: columns, spacing: OrbitSpacing.s) {
                            ForEach(fleet.machines(in: order)) { machine in
                                FleetTile(machine: machine, status: FleetStatus(machine, stale: stale, now: now)) { open(machine) }
                            }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                    }
                    .padding(.horizontal, OrbitSpacing.l)
                    .padding(.top, OrbitSpacing.xs)
                    .padding(.bottom, Self.bottomFade)
                }
                .scrollIndicators(.hidden)
                .refreshable { await model.load() }
                .onScrollPhaseChange { _, phase in scrolling = phase.isScrolling }
                // Tiles do not move under a finger or behind a sheet.
                .onChange(of: scrolling || machineOpen ? nil : fleet.ordered.map(\.id), initial: true) { _, next in
                    guard let next, next != order else { return }
                    withAnimation(order.isEmpty ? nil : OrbitMotion.animation(reduceMotion: reduceMotion)) { order = next }
                }
                .mask { edges }
            }
        }
    }

    /// Two columns on the Duo's outer display, four on the inner one.
    private var columns: [GridItem] {
        let minimum: CGFloat = typeSize.isAccessibilitySize ? 260 : 132
        let count = Int((width + OrbitSpacing.s) / (minimum + OrbitSpacing.s))
        return Array(repeating: GridItem(.flexible(), spacing: OrbitSpacing.s), count: min(max(count, 1), 4))
    }

    /// Tiles fade out under the controls above and below. The lower fade ends early, so no sliver of a tile shows.
    private var edges: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: OrbitSpacing.xs)
            Color.black
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.35), location: 0.4),
                                   .init(color: .clear, location: 0.75)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.bottomFade)
        }
    }
}

private struct FleetHeading: View {
    let fleet: Fleet
    let stale: Bool
    let now: Date
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Machines")
                .font(.title.bold())
                .foregroundStyle(theme.primary)
                .accessibilityAddTraits(.isHeader)
            Text(fleet.summary(stale: stale))
                .font(.subheadline)
                .foregroundStyle(theme.secondary)
            if stale {
                Label("Not current. Last check \(FleetFormat.time(fleet.checked, now: now))", systemImage: "clock.badge.exclamationmark")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.warning)
                    .padding(.top, 2)
            } else if let attention = fleet.attention {
                let level: FleetStatus.Level = attention.critical ? .critical : .warning
                Label(attention.text, systemImage: level.symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(level.color(theme))
                    .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FleetTile: View {
    let machine: FleetMachine
    let status: FleetStatus
    let action: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                DevicePicture(machine: machine, stale: status.level == .stale)
                    .frame(height: 80)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, OrbitSpacing.xs)
                Text(machine.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(dimmed ? theme.secondary : theme.primary)
                    .lineLimit(1)
                Text(status.line)
                    .font(.caption)
                    .foregroundStyle(isProblem ? status.level.color(theme) : theme.primary.opacity(0.74))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(OrbitSpacing.s)
            .overlay(alignment: .topLeading) {
                FleetStatusSymbol(level: status.level)
                    .padding(OrbitSpacing.s)
            }
            .orbitSurface(.tile, radius: theme.panelRadius)
            .contentShape(.rect(cornerRadius: theme.panelRadius, style: .continuous))
        }
        .buttonStyle(FleetTileStyle())
        .accessibilityLabel("\(machine.name), \(status.level.title)")
        .accessibilityValue(status.line)
        .accessibilityHint("Shows details")
    }

    private var isProblem: Bool { status.level == .warning || status.level == .critical }
    private var dimmed: Bool { status.level == .offline }
}

private struct FleetTileStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(OrbitMotion.animation(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// The machine's state as a shape, so it never depends on its color.
private struct FleetStatusSymbol: View {
    let level: FleetStatus.Level
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Image(systemName: level.symbol)
            .font(.system(size: level.symbolSize, weight: .bold))
            .foregroundStyle(level.color(theme))
            .frame(width: 16, height: 16, alignment: .leading)
            .accessibilityHidden(true)
    }
}

private struct DevicePicture: View {
    let machine: FleetMachine
    let stale: Bool

    var body: some View {
        let offline = machine.online == false && !stale
        Image("device-\(machine.kind.rawValue)")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .saturation(offline ? 0.45 : stale ? 0.6 : 1)
            .opacity(offline ? 0.7 : stale ? 0.75 : 1)
            .accessibilityHidden(true)
    }
}

private extension FleetStatus.Level {
    var symbol: String {
        switch self {
        case .online: "circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        case .offline: "circle"
        case .unknown: "questionmark.circle"
        case .stale: "clock"
        }
    }

    var symbolSize: CGFloat {
        switch self {
        case .online, .offline: 9
        case .warning, .critical, .unknown, .stale: 13
        }
    }

    func color(_ theme: OrbitTheme) -> Color {
        switch self {
        case .online: theme.ok
        case .warning: theme.warning
        case .critical: theme.critical
        case .offline, .unknown, .stale: theme.secondary
        }
    }
}

struct FleetMachineSheet: View {
    let model: FleetModel
    let id: FleetMachine.ID
    let home: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                if let fleet = model.fleet, let machine = fleet.machines.first(where: { $0.id == id }) {
                    let now = max(timeline.date, .now)
                    ScrollView {
                        FleetMachineDetail(machine: machine, checked: fleet.checked, stale: model.isStale(at: now), now: now)
                            .frame(maxWidth: 560)
                            .padding(.horizontal, OrbitSpacing.l)
                            .padding(.bottom, OrbitSpacing.l)
                            .frame(maxWidth: .infinity)
                    }
                    .refreshable { await model.load() }
                } else {
                    ContentUnavailableView("Machine not available", systemImage: "desktopcomputer",
                                           description: Text("The last report no longer lists it."))
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if hasSystemColumn {
                    SheetHomeItems(home: home, keyboardVisible: false)
                }
            }
        }
        .presentationBackground {
            Rectangle().fill(.regularMaterial).overlay(theme.windowFill)
        }
    }
}

private struct FleetMachineDetail: View {
    let machine: FleetMachine
    let checked: Date
    let stale: Bool
    let now: Date
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        let status = FleetStatus(machine, stale: stale, now: now)
        let details = FleetDetails(machine, stale: stale, now: now)
        VStack(spacing: OrbitSpacing.m) {
            VStack(spacing: OrbitSpacing.xxs) {
                DevicePicture(machine: machine, stale: status.level == .stale)
                    .frame(height: 152)
                Text(machine.name)
                    .font(.title2.bold())
                    .foregroundStyle(theme.primary)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: OrbitSpacing.xxs) {
                    FleetStatusSymbol(level: status.level)
                    Text(status.level.title)
                        .foregroundStyle(theme.primary)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
            .multilineTextAlignment(.center)
            if stale {
                section(nil) {
                    note("Last known values, not the current state.", symbol: "clock.badge.exclamationmark", color: theme.warning)
                }
            }
            if !machine.issues.isEmpty {
                section(heading("Issues")) {
                    ForEach(Array(machine.issues.enumerated()), id: \.offset) { _, issue in
                        note(issue.text, symbol: issue.critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
                             color: stale ? theme.secondary : issue.critical ? theme.critical : theme.warning)
                            .accessibilityLabel("\(issue.critical ? "Critical" : "Warning"): \(issue.text)")
                    }
                }
            }
            section(heading("Connections")) {
                ForEach(details.connections) { row($0) }
            }
            if !details.meters.isEmpty {
                section(heading("Usage")) {
                    ForEach(details.meters) { FleetMeter(meter: $0, stale: stale) }
                }
            }
            if !details.services.isEmpty {
                section(heading("Services")) {
                    ForEach(Array(details.services.enumerated()), id: \.offset) { row($1) }
                }
            }
            if !details.facts.isEmpty {
                section("About") {
                    ForEach(details.facts) { row($0) }
                }
            }
            Text("Last check \(FleetFormat.time(checked, now: now))")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
    }

    private func heading(_ title: String) -> String {
        stale ? "Last known \(title.lowercased())" : title
    }

    private func section(_ title: String?, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            if let title {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.secondary)
                    .padding(.leading, OrbitSpacing.xxs)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: OrbitSpacing.s) { content() }
                .padding(OrbitSpacing.m)
                .frame(maxWidth: .infinity)
                .orbitSurface(.row, radius: theme.fieldRadius)
        }
    }

    private func note(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OrbitSpacing.xs) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(text)
                .foregroundStyle(theme.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func row(_ row: FleetDetails.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OrbitSpacing.s) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .foregroundStyle(theme.primary)
                if let note = row.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                }
            }
            Spacer(minLength: OrbitSpacing.s)
            HStack(alignment: .firstTextBaseline, spacing: OrbitSpacing.xxs) {
                if let symbol = row.tone.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .bold))
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                        .foregroundStyle(row.tone == .on && !stale ? theme.ok : theme.secondary)
                }
                Text(row.value)
                    .foregroundStyle(row.tone == .on && !stale ? theme.primary : theme.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private extension FleetDetails.Row.Tone {
    var symbol: String? {
        switch self {
        case .on: "circle.fill"
        case .off: "circle"
        case .unknown: "questionmark"
        case .plain: nil
        }
    }
}

private struct FleetMeter: View {
    let meter: FleetDetails.Meter
    let stale: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(meter.title)
                    .foregroundStyle(theme.primary)
                Spacer()
                Text(FleetFormat.percent(meter.value))
                    .foregroundStyle(theme.secondary)
                    .monospacedDigit()
            }
            .font(.subheadline)
            GeometryReader { proxy in
                Capsule()
                    .fill(theme.primary.opacity(0.1))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(stale ? theme.secondary : meter.value >= 0.9 ? theme.warning : theme.accent)
                            .frame(width: max(5, proxy.size.width * meter.value))
                    }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meter.title)
        .accessibilityValue(FleetFormat.percent(meter.value))
    }
}
