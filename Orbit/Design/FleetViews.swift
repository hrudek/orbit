import SwiftUI

struct FleetNotice: View {
    let fleet: Fleet
    let stale: Bool
    let now: Date
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        if stale {
            line("Not current. Last check \(FleetFormat.time(fleet.checked, now: now))", symbol: "clock.badge.exclamationmark",
                 color: theme.warning)
        } else if let attention = fleet.attention {
            let level: FleetStatus.Level = attention.critical ? .critical : .warning
            line(attention.text, symbol: level.symbol, color: level.color(theme))
        }
    }

    private func line(_ text: String, symbol: String, color: Color) -> some View {
        Label {
            Text(text).foregroundStyle(theme.primary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .font(.subheadline.weight(.medium))
        .accessibilityElement(children: .combine)
    }
}

struct FleetTile: View {
    let machine: FleetMachine
    let status: FleetStatus
    let layout: GalleryLayout
    let open: () -> Void
    let refresh: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        GalleryTile(title: machine.name, line: status.line, symbol: status.symbol,
                    symbolColor: status.level.problemColor(theme), status: status.level.dot(theme),
                    dimmed: status.level == .offline, spokenTitle: "\(machine.name), \(status.level.title)",
                    zoomID: OrbitZoom.fleet(.machine(machine.id)), readings: readings, layout: layout, action: open) { _ in
            DevicePicture(machine: machine, stale: status.level == .stale)
        } items: {
            Button("Details", systemImage: "info.circle", action: open)
            Button("Copy Name", systemImage: "doc.on.doc") { UIPasteboard.general.string = machine.name }
            Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
        }
    }

    private var readings: [Reading] {
        [("CPU", machine.metrics?.cpu), ("RAM", machine.metrics?.memory), ("Disk", machine.metrics?.disk)]
            .compactMap { title, value in value.map { Reading(title: title, value: FleetFormat.percent($0)) } }
    }
}

extension FleetStatus.Level {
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

    func color(_ theme: OrbitTheme) -> Color {
        switch self {
        case .online: theme.ok
        case .warning: theme.warning
        case .critical: theme.critical
        case .offline, .unknown, .stale: theme.secondary
        }
    }

    func problemColor(_ theme: OrbitTheme) -> Color? {
        self == .warning || self == .critical ? color(theme) : nil
    }

    func dot(_ theme: OrbitTheme) -> Color {
        switch self {
        case .online, .warning, .critical: color(theme)
        case .offline, .unknown, .stale: Color(hex: 0x8A8A92)
        }
    }
}

struct FleetMachineSheet: View {
    let model: FleetModel
    let id: FleetMachine.ID
    @State private var terminal: FleetMachine?
    @Environment(\.colorScheme) private var colorScheme

    private var machine: FleetMachine? { model.fleet?.machines.first { $0.id == id } }

    var body: some View {
        OrbitSheet(title: machine?.name ?? "Machine", tint: machine?.kind.tint, detents: [.fraction(0.8), .large]) {
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                if let fleet = model.fleet, let machine {
                    let now = max(timeline.date, .now)
                    FleetDetailScroll(model: model) {
                        FleetMachineDetail(machine: machine, checked: fleet.checked, stale: model.isStale(at: now), now: now) {
                            terminal = machine
                        }
                    }
                } else {
                    ContentUnavailableView("Machine not available", systemImage: "desktopcomputer",
                                           description: Text("The last report no longer lists it."))
                }
            }
            .toolbar(removing: .title)
        }
        .fullScreenCover(item: $terminal) { TerminalFlow(machine: $0, colorScheme: colorScheme) }
    }
}

struct FleetDetailScroll<Content: View>: View {
    let model: FleetModel
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: 560)
                .padding(.horizontal, OrbitSpacing.m)
                .padding(.top, OrbitSpacing.xs)
                .padding(.bottom, OrbitSpacing.l)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.load() }
    }
}

extension FleetMachine.Kind {
    var tint: Color {
        switch self {
        case .laptop: Color(hex: 0xE39A78)
        case .desktop: Color(hex: 0x2FA58C)
        case .mini, .phone, .foldable: Color(hex: 0x6FA3C4)
        case .pi: Color(hex: 0x4FA277)
        case .cloud: Color(hex: 0x6E9BEA)
        case .gateway: Color(hex: 0x5A8FC0)
        case .server: Color(hex: 0x7C86C8)
        }
    }
}

private struct FleetMachineDetail: View {
    let machine: FleetMachine
    let checked: Date
    let stale: Bool
    let now: Date
    let openTerminal: () -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let status = FleetStatus(machine, stale: stale, now: now)
        let details = FleetDetails(machine, stale: stale, now: now)
        VStack(spacing: OrbitSpacing.m) {
            FleetHeader(title: machine.name, line: [status.level.title, machine.model, machine.os].compactMap(\.self).joined(separator: " · "),
                        picture: DevicePicture(machine: machine, stale: status.level == .stale))
            if !machine.kind.isPhone { terminalRow }
            if stale {
                FleetSection {
                    FleetNote(text: "Last known values, not the current state.", symbol: "clock.badge.exclamationmark", color: theme.warning)
                }
            }
            FleetIssues(issues: machine.issues, stale: stale)
            activity(details)
            FleetRows(rows: details.connections + details.services, title: stale ? "Last known status" : nil, stale: stale)
            FleetRows(rows: details.facts, stale: stale)
            FleetLastCheck(checked: checked, now: now)
        }
    }

    private var terminalRow: some View {
        FleetSection(spacing: 0, padding: 0) {
            Button(action: openTerminal) {
                FleetRow(row: .init(title: "Terminal", symbol: "terminal", value: ""), stale: stale)
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(theme.tertiary)
                            .padding(.trailing, OrbitSpacing.m)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func activity(_ details: FleetDetails) -> some View {
        FleetSection {
            HStack(spacing: OrbitSpacing.xs) {
                Image(systemName: details.online.symbol)
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                Text(details.online.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.primary)
                Spacer(minLength: OrbitSpacing.s)
                FleetValue(row: details.online, stale: stale)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
            if !details.meters.isEmpty {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: OrbitSpacing.s))
                    : AnyLayout(HStackLayout(spacing: OrbitSpacing.m))
                layout {
                    ForEach(details.meters) { FleetMeter(meter: $0, stale: stale) }
                }
            }
            if let note = details.online.note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct FleetHeader: View {
    let title: String
    let line: String
    let picture: DevicePicture
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(spacing: OrbitSpacing.xxs) {
            picture
                .frame(height: 124)
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(theme.primary)
                .accessibilityAddTraits(.isHeader)
            Text(line)
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
        .multilineTextAlignment(.center)
    }
}

struct FleetLastCheck: View {
    let checked: Date
    let now: Date
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Text("Last check \(FleetFormat.time(checked, now: now))")
            .font(.footnote)
            .foregroundStyle(theme.secondary)
    }
}

struct FleetRows: View {
    let rows: [FleetDetails.Row]
    var title: String?
    let stale: Bool
    @ScaledMetric(relativeTo: .body) private var iconSize = FleetRow.iconSize

    var body: some View {
        if !rows.isEmpty {
            FleetSection(title: title, spacing: 0, padding: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Divider().padding(.leading, OrbitSpacing.m + iconSize + OrbitSpacing.s)
                    }
                    FleetRow(row: item, stale: stale)
                }
            }
        }
    }
}

struct FleetSection<Content: View>: View {
    var title: String?
    var spacing = OrbitSpacing.s
    var padding = OrbitSpacing.m
    @ViewBuilder let content: Content
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            if let title {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.secondary)
                    .padding(.leading, OrbitSpacing.xxs)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: spacing) { content }
                .padding(padding)
                .frame(maxWidth: .infinity)
                .background(theme.night ? Color.white.opacity(0.07) : .white.opacity(0.8),
                            in: .rect(cornerRadius: theme.panelRadius, style: .continuous))
        }
    }
}

struct FleetNote: View {
    let text: String
    let symbol: String
    let color: Color
    @Environment(\.orbitTheme) private var theme

    var body: some View {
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
}

struct FleetIssues: View {
    let issues: [FleetMachine.Issue]
    let stale: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        if !issues.isEmpty {
            FleetSection(title: stale ? "Last known problems" : nil) {
                ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                    FleetNote(text: issue.text, symbol: issue.critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
                              color: stale ? theme.secondary : issue.critical ? theme.critical : theme.warning)
                        .accessibilityLabel("\(issue.critical ? "Critical" : "Warning"): \(issue.text)")
                }
            }
        }
    }
}

struct FleetRow: View {
    static let iconSize: CGFloat = 34

    let row: FleetDetails.Row
    let stale: Bool
    @Environment(\.orbitTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var iconSize = Self.iconSize

    var body: some View {
        HStack(spacing: OrbitSpacing.s) {
            Image(systemName: row.symbol)
                .font(.system(size: iconSize * 0.48, weight: .medium))
                .foregroundStyle(theme.primary)
                .frame(width: iconSize, height: iconSize)
                .background(theme.primary.opacity(0.09), in: .rect(cornerRadius: iconSize * 0.27, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(.body)
                    .foregroundStyle(theme.primary)
                if let note = row.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                }
            }
            Spacer(minLength: OrbitSpacing.s)
            FleetValue(row: row, stale: stale)
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, OrbitSpacing.m)
        .padding(.vertical, OrbitSpacing.xs)
        .frame(minHeight: 54)
        .accessibilityElement(children: .combine)
    }
}

private struct FleetValue: View {
    let row: FleetDetails.Row
    let stale: Bool
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            if let symbol = row.tone.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(row.tone == .on && !stale ? theme.ok : theme.secondary)
                    .accessibilityHidden(true)
            }
            Text(row.value)
                .foregroundStyle(row.tone == .on && !stale ? theme.primary : theme.secondary)
        }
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
                    .foregroundStyle(theme.secondary)
                Spacer(minLength: OrbitSpacing.xxs)
                Text(FleetFormat.percent(meter.value))
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.primary)
                    .monospacedDigit()
            }
            .font(.footnote)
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
