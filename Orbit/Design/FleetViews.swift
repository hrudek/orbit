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
                    symbolColor: isProblem ? status.level.color(theme) : nil, status: status.level.dot(theme),
                    dimmed: status.level == .offline, spokenTitle: "\(machine.name), \(status.level.title)",
                    zoomID: OrbitZoom.machine(machine.id), readings: readings, layout: layout, action: open) { _ in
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

    private var isProblem: Bool { status.level == .warning || status.level == .critical }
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

    func color(_ theme: OrbitTheme) -> Color {
        switch self {
        case .online: theme.ok
        case .warning: theme.warning
        case .critical: theme.critical
        case .offline, .unknown, .stale: theme.secondary
        }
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme

    private var machine: FleetMachine? { model.fleet?.machines.first { $0.id == id } }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            if let fleet = model.fleet, let machine {
                let now = max(timeline.date, .now)
                ScrollView {
                    FleetMachineDetail(machine: machine, checked: fleet.checked, stale: model.isStale(at: now), now: now) {
                        terminal = machine
                    }
                        .frame(maxWidth: 560)
                        .padding(.horizontal, OrbitSpacing.m)
                        .padding(.top, OrbitSpacing.l + OrbitSpacing.xs)
                        .padding(.bottom, OrbitSpacing.l)
                        .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .refreshable { await model.load() }
            } else {
                ContentUnavailableView("Machine not available", systemImage: "desktopcomputer",
                                       description: Text("The last report no longer lists it."))
            }
        }
        .overlay(alignment: .topTrailing) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.primary)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .padding(OrbitSpacing.s)
        }
        .fullScreenCover(item: $terminal) { TerminalFlow(machine: $0, colorScheme: colorScheme) }
        .presentationDetents([.fraction(0.8), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            theme.sheetFill.overlay(alignment: .top) {
                LinearGradient(colors: [(machine?.kind.tint ?? .clear).opacity(theme.night ? 0.42 : 0.3), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 420)
            }
        }
    }
}

private extension FleetMachine.Kind {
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
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 34

    var body: some View {
        let status = FleetStatus(machine, stale: stale, now: now)
        let details = FleetDetails(machine, stale: stale, now: now)
        VStack(spacing: OrbitSpacing.m) {
            VStack(spacing: OrbitSpacing.xxs) {
                DevicePicture(machine: machine, stale: status.level == .stale)
                    .frame(height: 124)
                Text(machine.name)
                    .font(.title3.bold())
                    .foregroundStyle(theme.primary)
                    .accessibilityAddTraits(.isHeader)
                Text([status.level.title, machine.model, machine.os].compactMap(\.self).joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
            }
            .multilineTextAlignment(.center)
            if !machine.kind.isPhone { terminalRow }
            if stale {
                section(nil) {
                    note("Last known values, not the current state.", symbol: "clock.badge.exclamationmark", color: theme.warning)
                }
            }
            if !machine.issues.isEmpty {
                section(stale ? "Last known problems" : nil) {
                    ForEach(Array(machine.issues.enumerated()), id: \.offset) { _, issue in
                        note(issue.text, symbol: issue.critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
                             color: stale ? theme.secondary : issue.critical ? theme.critical : theme.warning)
                            .accessibilityLabel("\(issue.critical ? "Critical" : "Warning"): \(issue.text)")
                    }
                }
            }
            activity(details)
            rows(details.connections + details.services, title: stale ? "Last known status" : nil)
            rows(details.facts, title: nil)
            Text("Last check \(FleetFormat.time(checked, now: now))")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
    }

    private var terminalRow: some View {
        section(nil, spacing: 0, padding: 0) {
            Button(action: openTerminal) {
                row(FleetDetails.Row(title: "Terminal", symbol: "terminal", value: ""))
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
        section(nil) {
            HStack(spacing: OrbitSpacing.xs) {
                Image(systemName: details.online.symbol)
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                Text(details.online.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.primary)
                Spacer(minLength: OrbitSpacing.s)
                value(details.online)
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

    @ViewBuilder private func rows(_ rows: [FleetDetails.Row], title: String?) -> some View {
        if !rows.isEmpty {
            section(title, spacing: 0, padding: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Divider().padding(.leading, OrbitSpacing.m + iconSize + OrbitSpacing.s)
                    }
                    row(item)
                }
            }
        }
    }

    private func section(_ title: String?, spacing: CGFloat = OrbitSpacing.s, padding: CGFloat = OrbitSpacing.m,
                         @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            if let title {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.secondary)
                    .padding(.leading, OrbitSpacing.xxs)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: spacing) { content() }
                .padding(padding)
                .frame(maxWidth: .infinity)
                .background(theme.night ? Color.white.opacity(0.07) : .white.opacity(0.8),
                            in: .rect(cornerRadius: theme.panelRadius, style: .continuous))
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
            value(row)
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, OrbitSpacing.m)
        .padding(.vertical, OrbitSpacing.xs)
        .frame(minHeight: 54)
        .accessibilityElement(children: .combine)
    }

    private func value(_ row: FleetDetails.Row) -> some View {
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
