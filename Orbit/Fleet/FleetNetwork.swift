import Foundation

/// The user's network as the optional `network` of the fleet report describes it (docs/fleet.md).
struct FleetNetwork: Equatable, Sendable {
    enum Freshness: Equatable, Sendable {
        case current
        /// The last collection from UniFi failed.
        case unavailable
        case old
    }

    struct Internet: Equatable, Sendable {
        var state: FleetMachine.Switch
        var latency: Double?
    }

    struct Clients: Equatable, Sendable {
        var wifi: Int?
        var wired: Int?

        /// Nil unless both are known.
        var total: Int? { wifi.flatMap { wifi in wired.map { wifi + $0 } } }
    }

    struct Uplink: Equatable, Sendable {
        var via: String?
        var mbps: Double?
        var expectedMbps: Double?
    }

    struct Device: Identifiable, Equatable, Sendable {
        enum Kind: String, CaseIterable, Sendable {
            case gateway, `switch`, accesspoint, other
        }

        var id: String
        var name: String
        var kind: Kind
        var model: String?
        /// Nil when the report does not say.
        var online: Bool?
        var clients: Int?
        var uptime: TimeInterval?
        var uplink: Uplink?
    }

    /// Whether the last collection worked; if not, everything else is from the one before.
    var available: Bool
    /// When the last successful collection was.
    var checked: Date
    var internet: Internet
    var clients: Clients?
    var devices: [Device]

    /// Nil without a time or anything to show.
    init?(json: JSONValue) {
        guard let checked = json["checked"]?.fleetDate else { return nil }
        self.checked = checked
        available = json["available"]?.bool ?? true
        internet = Internet(state: .init(json: json["internet"]?["state"]),
                            latency: json["internet"]?["latencyMs"]?.fleetNumber.flatMap { $0 >= 0 ? $0 : nil })
        clients = json["clients"].flatMap(Clients.init(json:))
        var ids: Set<String> = []
        devices = (json["devices"]?.array ?? []).compactMap(Device.init(json:)).filter { ids.insert($0.id).inserted }
        if json["internet"]?.object == nil && clients == nil && devices.isEmpty { return nil }
    }

    /// Apart from the machines' report: `reportStale` only tells whether that still says how the last collection went.
    func freshness(at now: Date, loadFailed: Bool, reportStale: Bool) -> Freshness {
        if !available && !reportStale { return .unavailable }
        return !available || loadFailed || Fleet.isStale(checked, at: now) ? .old : .current
    }

    /// The most serious first, however old the report is.
    var problems: [FleetMachine.Issue] {
        (internet.state == .off ? [.init(critical: true, text: "Internet offline")] : [])
            + devices.filter { $0.online == false }.map { .init(critical: false, text: "\($0.name) offline") }
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || (["Network", "UniFi", "Internet"] + devices.flatMap { [$0.name, $0.model] })
            .contains { $0?.localizedStandardContains(query) == true }
    }
}

private extension FleetNetwork.Clients {
    init?(json: JSONValue) {
        self.init(wifi: json["wifi"]?.fleetCount, wired: json["wired"]?.fleetCount)
        if self == Self() { return nil }
    }
}

private extension FleetNetwork.Uplink {
    init?(json: JSONValue) {
        func speed(_ key: String) -> Double? { json[key]?.fleetNumber.flatMap { $0 > 0 ? $0 : nil } }
        self.init(via: json["via"]?.fleetText, mbps: speed("mbps"), expectedMbps: speed("expectedMbps"))
        if self == Self() { return nil }
    }
}

private extension FleetNetwork.Device {
    init?(json: JSONValue) {
        guard let id = json["id"]?.fleetText ?? json["name"]?.fleetText else { return nil }
        self.init(id: id, name: json["name"]?.fleetText ?? id,
                  kind: json["kind"]?.string.flatMap(Kind.init(rawValue:)) ?? .other,
                  model: json["model"]?.fleetText, online: json["online"]?.bool, clients: json["clients"]?.fleetCount,
                  uptime: json["uptimeSeconds"]?.fleetNumber.flatMap { $0 >= 0 ? $0 : nil },
                  uplink: json["uplink"].flatMap(FleetNetwork.Uplink.init(json:)))
    }
}

private extension JSONValue {
    var fleetCount: Int? { int.flatMap { (0...1_000_000).contains($0) ? $0 : nil } }
}

/// A tile of the report: a machine or the network.
enum FleetEntry: Identifiable, Equatable, Sendable {
    enum ID: Hashable, Sendable {
        case machine(FleetMachine.ID)
        case network
    }

    case machine(FleetMachine)
    case network(FleetNetwork)

    var id: ID {
        switch self {
        case .machine(let machine): .machine(machine.id)
        case .network: .network
        }
    }

    func matches(_ query: String) -> Bool {
        switch self {
        case .machine(let machine): machine.matches(query)
        case .network(let network): network.matches(query)
        }
    }
}

extension Fleet {
    func entries(by sort: FleetSort, networkFirst: Bool) -> [FleetEntry] {
        let machines = ordered(by: sort).map(FleetEntry.machine)
        let network = network.map { [FleetEntry.network($0)] } ?? []
        return networkFirst ? network + machines : machines + network
    }

    /// The entries in a given order, those it does not name last.
    func entries(in order: [FleetEntry.ID], networkFirst: Bool) -> [FleetEntry] {
        let all = entries(by: .problems, networkFirst: networkFirst)
        return order.compactMap { id in all.first { $0.id == id } } + all.filter { !order.contains($0.id) }
    }
}

extension FleetStatus {
    init(_ network: FleetNetwork, freshness: FleetNetwork.Freshness, now: Date) {
        let problems = network.problems
        let unknown = network.devices.count { $0.online == nil }
        switch freshness {
        case .unavailable:
            self.init(level: .stale, line: "UniFi unavailable", symbol: "clock")
        case .old:
            self.init(level: .stale, line: "Checked \(FleetFormat.ago(network.checked, now: now))", symbol: "clock")
        case .current:
            if let first = problems.first {
                self.init(level: first.critical ? .critical : .warning,
                          line: first.critical || problems.count == 1 ? first.text : "\(problems.count.formatted()) devices offline",
                          symbol: first.critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
            } else if network.internet.state == .unknown {
                self.init(level: .unknown, line: "Internet unknown", symbol: "questionmark.circle")
            } else if unknown > 0 {
                self.init(level: .unknown, line: "\(unknown.formatted()) \(unknown == 1 ? "device" : "devices") unknown",
                          symbol: "questionmark.circle")
            } else {
                self.init(level: .online, line: network.onlineDevices.map { "\($0) online" } ?? "Internet online", symbol: "wifi")
            }
        }
    }
}

extension FleetNetwork {
    /// "5 of 6"
    var onlineDevices: String? {
        devices.isEmpty ? nil : "\(devices.count { $0.online == true }.formatted()) of \(devices.count.formatted())"
    }

    func latency(locale: Locale = .current) -> String? {
        guard internet.state == .on, let latency = internet.latency else { return nil }
        return latency < 0.5 ? "<1 ms" : "\(latency.formatted(.number.precision(.fractionLength(0)).locale(locale))) ms"
    }
}

/// The rows of the network's detail sheet. What the report leaves out has no row.
struct FleetNetworkDetails: Equatable, Sendable {
    struct Group: Equatable, Sendable, Identifiable {
        var title: String
        var rows: [FleetDetails.Row]

        var id: String { title }
    }

    var totals: [FleetDetails.Row]
    var groups: [Group]

    init(_ network: FleetNetwork, stale: Bool = false, locale: Locale = .current) {
        totals = [Self.internet(network, stale: stale, locale: locale)]
        if let clients = network.clients {
            let parts = [clients.wifi.map { "\($0.formatted(.number.locale(locale))) on Wi-Fi" },
                         clients.wired.map { "\($0.formatted(.number.locale(locale))) wired" }].compactMap(\.self).joined(separator: " · ")
            let total = clients.total?.formatted(.number.locale(locale))
            totals.append(.init(title: "Clients", symbol: "laptopcomputer.and.iphone", value: total ?? parts, note: total == nil ? nil : parts))
        }
        groups = FleetNetwork.Device.Kind.allCases.compactMap { kind in
            let devices = network.devices.filter { $0.kind == kind }
            return devices.isEmpty ? nil : Group(title: devices.count == 1 ? kind.title : kind.plural,
                                                 rows: devices.map { Self.row($0, stale: stale, locale: locale) })
        }
    }

    private static func internet(_ network: FleetNetwork, stale: Bool, locale: Locale) -> FleetDetails.Row {
        let online: Bool? = switch network.internet.state {
        case .on: true
        case .off: false
        case .unknown: nil
        }
        return .init(title: "Internet", symbol: "globe", value: .online(online, stale: stale),
                     note: network.latency(locale: locale).map { "Latency \($0)" }, tone: .init(online: online))
    }

    private static func row(_ device: FleetNetwork.Device, stale: Bool, locale: Locale) -> FleetDetails.Row {
        var facts = [device.model]
        var uplink: String?
        if device.online != false {
            facts.append(device.uptime.map { "Up \(FleetFormat.uptime($0, locale: locale))" })
            if device.kind == .accesspoint {
                facts.append(device.clients.map { "\($0.formatted(.number.locale(locale))) \($0 == 1 ? "client" : "clients")" })
            }
            uplink = device.uplink.flatMap { Self.uplink($0, locale: locale) }
        }
        let first = facts.compactMap(\.self).joined(separator: " · ")
        let note = [first.isEmpty ? nil : first, uplink].compactMap(\.self).joined(separator: "\n")
        return .init(title: device.name, symbol: device.kind.symbol, value: .online(device.online, stale: stale),
                     note: note.isEmpty ? nil : note, tone: .init(online: device.online))
    }

    /// "Uplink 100 Mbit/s via Studio Switch, both ends support 1 Gbit/s"
    private static func uplink(_ uplink: FleetNetwork.Uplink, locale: Locale) -> String? {
        let speed = uplink.mbps.map { FleetFormat.speed($0, locale: locale) }
        let link = [speed, uplink.via.map { "via \($0)" }].compactMap(\.self)
        guard !link.isEmpty else { return nil }
        let text = "Uplink " + link.joined(separator: " ")
        guard let mbps = uplink.mbps, let expected = uplink.expectedMbps, mbps < expected else { return text }
        return "\(text), both ends support \(FleetFormat.speed(expected, locale: locale))"
    }
}

private extension FleetNetwork.Device.Kind {
    var title: String {
        switch self {
        case .gateway: "Gateway"
        case .switch: "Switch"
        case .accesspoint: "Access Point"
        case .other: "Other Device"
        }
    }

    var plural: String { self == .switch ? "Switches" : title + "s" }

    var symbol: String {
        switch self {
        case .gateway: "wifi.router"
        case .switch: "cable.connector"
        case .accesspoint: "wifi"
        case .other: "network"
        }
    }
}

extension FleetFormat {
    /// "100 Mbit/s", "2.5 Gbit/s"
    static func speed(_ mbps: Double, locale: Locale = .current) -> String {
        let (value, unit) = mbps < 1_000 ? (mbps, "Mbit/s") : (mbps / 1_000, "Gbit/s")
        return "\(value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) \(unit)"
    }
}
