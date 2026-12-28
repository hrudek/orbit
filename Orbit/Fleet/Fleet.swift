import Foundation

/// The user's machines as the `current` tool of the Executor app `orbit-fleet` reports them (docs/fleet.md).
struct Fleet: Equatable, Sendable {
    static let staleAfter: TimeInterval = 10 * 60

    var checked: Date
    var machines: [FleetMachine]

    /// Nil for a report that says it is not available, or one without a time or machines.
    init?(json: JSONValue) {
        guard json["available"]?.bool != false, let checked = json["checked"]?.fleetDate,
              let items = json["machines"]?.array else { return nil }
        var ids: Set<String> = []
        self.checked = checked
        machines = items.compactMap(FleetMachine.init(json:)).filter { ids.insert($0.id).inserted }
        if machines.isEmpty { return nil }
    }

    func isStale(at now: Date) -> Bool {
        // A report from the future comes from a wrong clock and says nothing about now.
        abs(now.timeIntervalSince(checked)) > Self.staleAfter
    }

    /// The machines that need attention first (critical, then offline, then warnings) and the other phones last;
    /// equal ones keep the order of the report.
    var ordered: [FleetMachine] {
        let ranks = machines.map { machine in
            switch machine.attention {
            case .critical?: 0
            case .offline?: 1
            case .some: 2
            case nil: machine.kind.isPhone ? 4 : 3
            }
        }
        return (0...4).flatMap { rank in zip(machines, ranks).filter { $1 == rank }.map(\.0) }
    }

    func ordered(by sort: FleetSort) -> [FleetMachine] {
        switch sort {
        case .problems: ordered
        case .name: machines.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// The machines in a given order, those it does not name last.
    func machines(in order: [FleetMachine.ID]) -> [FleetMachine] {
        let named = order.compactMap { id in machines.first { $0.id == id } }
        return named + ordered.filter { !order.contains($0.id) }
    }

    /// How many machines need attention, and whether one of them is critical.
    var attention: (text: String, critical: Bool)? {
        let levels = machines.compactMap(\.attention)
        guard !levels.isEmpty else { return nil }
        return ("\(levels.count.formatted()) \(levels.count == 1 ? "needs" : "need") attention", levels.contains(.critical))
    }
}

enum FleetSort: String, CaseIterable, Sendable {
    case problems, name

    var title: String {
        switch self {
        case .problems: "Problems First"
        case .name: "Name"
        }
    }
}

struct FleetMachine: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case laptop, desktop, mini, pi, cloud, gateway, server, phone, foldable

        var isPhone: Bool { self == .phone || self == .foldable }
    }

    enum Switch: String, Sendable {
        case on, off, unknown
    }

    enum AgentServer: String, Sendable {
        case running, installed, missing, unknown
    }

    struct Tailscale: Equatable, Sendable {
        var state: Switch
        var version: String?
        var updateAvailable: Bool
    }

    struct T3: Equatable, Sendable {
        var state: AgentServer
        var version: String?
    }

    struct Metrics: Equatable, Sendable {
        var cpu: Double?
        var memory: Double?
        var disk: Double?
        var uptime: TimeInterval?
        var temperature: Double?
        var battery: Double?
        var charging: Bool?
    }

    struct Service: Equatable, Sendable {
        var name: String
        var state: Switch
        var detail: String?
    }

    /// How to log in over SSH. Only a suggestion for the first set-up of a terminal.
    struct Login: Equatable, Sendable {
        var host: String?
        var port: Int?
        var user: String?
    }

    struct Issue: Equatable, Sendable {
        var critical: Bool
        var text: String
    }

    var id: String
    var name: String
    var kind: Kind
    var model: String?
    var os: String?
    /// The id of its photo in `FleetPictures`.
    var picture: String?
    /// Nil when the report does not say.
    var online: Bool?
    var lastSeen: Date?
    var tailscale: Tailscale?
    var ssh: Switch?
    var login: Login?
    var t3: T3?
    var metrics: Metrics?
    var services: [Service]
    /// The most serious first.
    var issues: [Issue]

    init?(json: JSONValue) {
        guard let id = json["id"]?.fleetText ?? json["name"]?.fleetText else { return nil }
        self.id = id
        name = json["name"]?.fleetText ?? id
        kind = json["kind"]?.string.flatMap(Kind.init(rawValue:)) ?? .server
        model = json["model"]?.fleetText
        os = json["os"]?.fleetText
        picture = json["picture"]?.string.flatMap { FleetPictures.isID($0) ? $0 : nil }
        online = json["online"]?.bool
        lastSeen = json["lastSeen"]?.fleetDate
        tailscale = json["tailscale"].flatMap { value in
            value.object.map { _ in
                Tailscale(state: Switch(json: value["state"]), version: value["version"]?.fleetText,
                          updateAvailable: value["updateAvailable"]?.bool ?? false)
            }
        }
        ssh = json["ssh"].flatMap { $0 == .null ? nil : Switch(json: $0) }
        login = json["login"].flatMap { value in
            value.object.map { _ in
                Login(host: value["host"]?.fleetText, port: value["port"]?.int.flatMap { (1...65535).contains($0) ? $0 : nil },
                      user: value["user"]?.fleetText)
            }
        }
        t3 = json["t3"].flatMap { value in
            value.object.map { _ in
                T3(state: value["state"]?.string.flatMap(AgentServer.init(rawValue:)) ?? .unknown,
                   version: value["version"]?.fleetText)
            }
        }
        metrics = json["metrics"].flatMap(Metrics.init(json:))
        services = (json["services"]?.array ?? []).compactMap { value in
            value["name"]?.fleetText.map {
                Service(name: $0, state: Switch(json: value["state"]), detail: value["detail"]?.fleetText)
            }
        }
        let issues = (json["issues"]?.array ?? []).compactMap { value in
            value["text"]?.fleetText.map { Issue(critical: value["level"]?.string == "critical", text: $0) }
        }
        self.issues = issues.filter(\.critical) + issues.filter { !$0.critical }
    }
}

extension FleetMachine {
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || [name, model, os, kind.rawValue].contains { $0?.localizedStandardContains(query) == true }
    }
}

extension FleetMachine.Switch {
    init(json: JSONValue?) {
        self = json?.string.flatMap(Self.init(rawValue:)) ?? .unknown
    }
}

extension FleetMachine.Metrics {
    init?(json: JSONValue) {
        func fraction(_ key: String) -> Double? { json[key]?.fleetNumber.map { min(max($0, 0), 1) } }
        self.init(cpu: fraction("cpu"), memory: fraction("memory"), disk: fraction("disk"),
                  uptime: json["uptimeSeconds"]?.fleetNumber.flatMap { $0 >= 0 ? $0 : nil },
                  temperature: json["temperatureC"]?.fleetNumber, battery: fraction("battery"),
                  charging: json["charging"]?.bool)
        if self == Self() { return nil }
    }
}

private extension JSONValue {
    var fleetText: String? {
        string.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    var fleetNumber: Double? {
        switch self {
        case .int(let value): Double(value)
        case .double(let value) where value.isFinite: value
        default: nil
        }
    }

    var fleetDate: Date? {
        guard let string else { return nil }
        return (try? Date(string, strategy: .iso8601))
            ?? (try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
