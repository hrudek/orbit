import Foundation

/// The rows of a machine's detail sheet. What the report leaves out has no row.
struct FleetDetails: Equatable, Sendable {
    struct Row: Equatable, Sendable, Identifiable {
        enum Tone: Equatable, Sendable {
            case on, off, unknown, plain
        }

        var title: String
        var symbol: String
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

    var online: Row
    var connections: [Row]
    var meters: [Meter]
    var facts: [Row]
    var services: [Row]

    init(_ machine: FleetMachine, stale: Bool = false, now: Date, locale: Locale = .current) {
        online = Self.online(machine, stale: stale, now: now)
        var connections: [Row] = []
        if let tailscale = machine.tailscale {
            let version = tailscale.version.map { "Version \($0)" }
            let note = [version, tailscale.updateAvailable ? "Update available" : nil].compactMap(\.self).joined(separator: " · ")
            connections.append(Row(title: "Tailscale", symbol: "point.3.connected.trianglepath.dotted", value: tailscale.state.title, note: note.isEmpty ? nil : note,
                                   tone: tailscale.state.tone))
        }
        if let t3 = machine.t3 {
            connections.append(Row(title: "T3 Code", symbol: "chevron.left.forwardslash.chevron.right", value: t3.state.title, note: t3.version.map { "Version \($0)" },
                                   tone: t3.state.tone))
        }
        if let ssh = machine.ssh {
            connections.append(Row(title: "SSH", symbol: "terminal", value: ssh.title, tone: ssh.tone))
        }
        self.connections = connections

        let metrics = machine.metrics
        meters = [("CPU", metrics?.cpu), ("RAM", metrics?.memory), ("Disk", metrics?.disk)]
            .compactMap { title, value in value.map { Meter(title: title, value: $0) } }

        var facts: [Row] = []
        if let model = machine.model { facts.append(Row(title: "Model", symbol: "cpu", value: model)) }
        if let os = machine.os { facts.append(Row(title: "System", symbol: "gearshape.2", value: os)) }
        if let uptime = metrics?.uptime {
            facts.append(Row(title: "Uptime", symbol: "clock", value: FleetFormat.uptime(uptime, locale: locale)))
        }
        if let temperature = metrics?.temperature {
            facts.append(Row(title: "Temperature", symbol: "thermometer.medium",
                             value: UnitFormatter(locale: locale).string(temperature.rounded(), display: .temperature, symbol: nil)))
        }
        if let battery = metrics?.battery {
            facts.append(Row(title: "Battery", symbol: "battery.75percent", value: FleetFormat.percent(battery, locale: locale)
                                 + (metrics?.charging == true ? ", charging" : "")))
        }
        self.facts = facts
        services = machine.services.map { Row(title: $0.name, symbol: "shippingbox", value: $0.state.title, note: $0.detail, tone: $0.state.tone) }
    }

    private static func online(_ machine: FleetMachine, stale: Bool, now: Date) -> Row {
        let seen = machine.lastSeen.map { "Last seen \(FleetFormat.ago($0, now: now))" }
        return switch machine.online {
        case true?: Row(title: "Activity", symbol: "waveform.path.ecg", value: .online(true, stale: stale),
                        note: stale ? seen : nil, tone: .on)
        case false?: Row(title: "Activity", symbol: "waveform.path.ecg", value: .online(false, stale: stale), note: seen, tone: .off)
        case nil: Row(title: "Activity", symbol: "waveform.path.ecg", value: .online(nil, stale: stale), note: seen, tone: .unknown)
        }
    }
}

extension String {
    static func online(_ online: Bool?, stale: Bool) -> String {
        guard let online else { return "Unknown" }
        return stale ? online ? "Was online" : "Was offline" : online ? "Online" : "Offline"
    }
}

extension FleetDetails.Row.Tone {
    init(online: Bool?) {
        self = online.map { $0 ? .on : .off } ?? .unknown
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
