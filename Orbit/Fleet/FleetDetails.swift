import Foundation

/// The rows of a machine's detail sheet. What the report leaves out has no row.
struct FleetDetails: Equatable, Sendable {
    struct Row: Equatable, Sendable, Identifiable {
        enum Tone: Equatable, Sendable {
            case on, off, unknown, plain
        }

        var title: String
        var value: String
        var note: String?
        var tone = Tone.plain

        var id: String { title }
    }

    struct Meter: Equatable, Sendable, Identifiable {
        var title: String
        var value: Double

        var id: String { title }
    }

    var connections: [Row]
    var meters: [Meter]
    var facts: [Row]
    var services: [Row]

    init(_ machine: FleetMachine, stale: Bool = false, now: Date, locale: Locale = .current) {
        var connections = [Self.online(machine, stale: stale, now: now)]
        if let tailscale = machine.tailscale {
            let version = tailscale.version.map { "Version \($0)" }
            let note = [version, tailscale.updateAvailable ? "Update available" : nil].compactMap(\.self).joined(separator: " · ")
            connections.append(Row(title: "Tailscale", value: tailscale.state.title, note: note.isEmpty ? nil : note,
                                   tone: tailscale.state.tone))
        }
        if let ssh = machine.ssh {
            connections.append(Row(title: "SSH", value: ssh.title, tone: ssh.tone))
        }
        if let t3 = machine.t3 {
            connections.append(Row(title: "T3 Code", value: t3.state.title, note: t3.version.map { "Version \($0)" },
                                   tone: t3.state.tone))
        }
        self.connections = connections

        let metrics = machine.metrics
        meters = [("CPU", metrics?.cpu), ("Memory", metrics?.memory), ("Disk", metrics?.disk)]
            .compactMap { title, value in value.map { Meter(title: title, value: $0) } }

        var facts: [Row] = []
        if let model = machine.model { facts.append(Row(title: "Model", value: model)) }
        if let os = machine.os { facts.append(Row(title: "System", value: os)) }
        if let uptime = metrics?.uptime {
            facts.append(Row(title: "Uptime", value: FleetFormat.uptime(uptime, locale: locale)))
        }
        if let temperature = metrics?.temperature {
            facts.append(Row(title: "Temperature",
                             value: UnitFormatter(locale: locale).string(temperature.rounded(), display: .temperature, symbol: nil)))
        }
        if let battery = metrics?.battery {
            facts.append(Row(title: "Battery", value: FleetFormat.percent(battery, locale: locale)
                                 + (metrics?.charging == true ? ", charging" : "")))
        }
        self.facts = facts
        services = machine.services.map { Row(title: $0.name, value: $0.state.title, note: $0.detail, tone: $0.state.tone) }
    }

    private static func online(_ machine: FleetMachine, stale: Bool, now: Date) -> Row {
        let seen = machine.lastSeen.map { "Last seen \(FleetFormat.ago($0, now: now))" }
        return switch machine.online {
        case true?: Row(title: "Online", value: stale ? "Was online" : "Yes", note: stale ? seen : nil, tone: .on)
        case false?: Row(title: "Online", value: stale ? "Was offline" : "No", note: seen, tone: .off)
        case nil: Row(title: "Online", value: "Unknown", note: seen, tone: .unknown)
        }
    }
}

private extension FleetMachine.Switch {
    var title: String {
        switch self {
        case .on: "On"
        case .off: "Off"
        case .unknown: "Unknown"
        }
    }

    var tone: FleetDetails.Row.Tone {
        switch self {
        case .on: .on
        case .off: .off
        case .unknown: .unknown
        }
    }
}

private extension FleetMachine.AgentServer {
    var title: String {
        switch self {
        case .running: "Running"
        case .installed: "Not running"
        case .missing: "Not installed"
        case .unknown: "Unknown"
        }
    }

    var tone: FleetDetails.Row.Tone {
        switch self {
        case .running: .on
        case .installed, .missing: .off
        case .unknown: .unknown
        }
    }
}
