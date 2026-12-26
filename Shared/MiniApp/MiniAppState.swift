import Foundation

public enum StateKind: String, Codable, CaseIterable, Sendable {
    case number, text, flag, list
}

public struct MiniAppStateSpec: Codable, Hashable, Sendable {
    public var kind: StateKind
    public var initial: ActionValue?
    public var min: Double?
    public var max: Double?
    public var daily: Bool?

    public init(kind: StateKind, initial: ActionValue? = nil, min: Double? = nil, max: Double? = nil, daily: Bool? = nil) {
        self.kind = kind
        self.initial = initial
        self.min = min
        self.max = max
        self.daily = daily
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(StateKind.self, forKey: .kind)
        initial = container.lenient(ActionValue.self, forKey: .initial)
        min = container.lenient(Double.self, forKey: .min)
        max = container.lenient(Double.self, forKey: .max)
        daily = container.lenient(Bool.self, forKey: .daily)
    }

    public var initialValue: StateValue {
        switch kind {
        case .number: .number(clamp(initial?.number ?? 0))
        case .text: .text(initial?.text ?? "")
        case .flag: .flag(initial?.bool ?? false)
        case .list: .list([])
        }
    }

    public func clamp(_ number: Double) -> Double {
        var value = number
        if let min { value = Swift.max(value, min) }
        if let max { value = Swift.min(value, max) }
        return value
    }
}

public enum StateValue: Codable, Hashable, Sendable {
    case number(Double)
    case text(String)
    case flag(Bool)
    case list([String])
}

public struct MiniAppStateRecord: Codable, Hashable, Sendable {
    public var values: [String: StateValue]
    public var changedAt: [String: Date]

    public init(values: [String: StateValue] = [:], changedAt: [String: Date] = [:]) {
        self.values = values
        self.changedAt = changedAt
    }

    public func value(_ name: String, spec: MiniAppStateSpec, now: Date = .now, calendar: Calendar = .current) -> StateValue {
        guard let stored = values[name], Self.matches(stored, spec.kind) else { return spec.initialValue }
        if spec.daily == true, let changed = changedAt[name], !calendar.isDate(changed, inSameDayAs: now) {
            return spec.initialValue
        }
        return stored
    }

    static func matches(_ value: StateValue, _ kind: StateKind) -> Bool {
        switch (value, kind) {
        case (.number, .number), (.text, .text), (.flag, .flag), (.list, .list): true
        default: false
        }
    }

    public func points(specs: [String: MiniAppStateSpec], now: Date = .now, calendar: Calendar = .current) -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        for (name, spec) in specs {
            let expiry = spec.daily == true ? midnight : nil
            let initial = Self.dataValues(spec.initialValue)
            for (suffix, value) in Self.dataValues(value(name, spec: spec, now: now, calendar: calendar)) {
                points["state.\(name)" + suffix] = DataPoint(value, updatedAt: now, expiresAt: expiry,
                                                              expiredValue: expiry == nil ? nil : initial[suffix])
            }
        }
        return points
    }

    static func dataValues(_ value: StateValue) -> [String: DataValue] {
        switch value {
        case .number(let number): ["": .number(number)]
        case .text(let text): ["": .text(text)]
        case .flag(let on): ["": .number(on ? 1 : 0)]
        case .list(let items): ["": .text(items.joined(separator: "\n")), ".count": .number(Double(items.count))]
        }
    }

    public mutating func apply(_ action: String, _ params: [String: ActionValue], specs: [String: MiniAppStateSpec],
                               now: Date = .now, calendar: Calendar = .current) throws(ActionFailure) {
        guard case .text(let name)? = params["state"], let spec = specs[name] else {
            throw ActionFailure("state is not declared")
        }
        let current = value(name, spec: spec, now: now, calendar: calendar)
        let next: StateValue
        switch (action, current) {
        case ("state.increment", .number(let number)):
            next = .number(spec.clamp(number + (params["by"]?.number ?? 1)))
        case ("state.setNumber", .number):
            guard let number = params["value"]?.number else { throw ActionFailure("value is missing") }
            next = .number(spec.clamp(number))
        case ("state.setText", .text):
            next = .text(String((params["text"]?.text ?? "").prefix(ActionCatalog.textLength)))
        case ("state.toggle", .flag(let on)):
            next = .flag(params["on"]?.bool ?? !on)
        case ("state.append", .list(let items)):
            guard let text = params["text"]?.text, !text.isEmpty else { throw ActionFailure("text is missing") }
            guard items.count < ActionCatalog.listLength else { throw ActionFailure("the list is full (\(ActionCatalog.listLength) items)") }
            next = .list(items + [String(text.prefix(ActionCatalog.textLength))])
        case ("state.removeLast", .list(let items)):
            next = .list(Array(items.dropLast()))
        case ("state.reset", _):
            next = spec.initialValue
        default:
            throw ActionFailure("\(action) does not fit state \(name) (\(spec.kind.rawValue))")
        }
        values[name] = next
        changedAt[name] = now
    }
}

public final class MiniAppStateStore: Sendable {
    public static let shared = MiniAppStateStore(directory: OrbitShared.containerURL.appending(path: "MiniAppState", directoryHint: .isDirectory))

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private func url(_ id: String) -> URL {
        directory.appending(path: "\(id).json")
    }

    private var lockURL: URL {
        directory.appending(path: "state.lock")
    }

    public func load(_ id: String) -> MiniAppStateRecord {
        (try? Data(contentsOf: url(id))).flatMap { try? JSONDecoder().decode(MiniAppStateRecord.self, from: $0) } ?? MiniAppStateRecord()
    }

    /// Changes the stored record. The app and its widget extension both write, so the change starts from what is on
    /// disk, under a lock that both take.
    public func update(_ id: String, _ change: (inout MiniAppStateRecord) throws -> Void) throws {
        try FileLock.hold(lockURL) {
            var record = load(id)
            try change(&record)
            try JSONEncoder().encode(record).write(to: url(id), options: .atomic)
        }
    }

    /// Flips the app's `widgets.tapToggle` flag, if it has one.
    public func flipTapToggle(of manifest: MiniAppManifest) throws {
        guard let name = manifest.widgets.tapToggle else { return }
        try update(manifest.id) { try $0.apply("state.toggle", ["state": .text(name)], specs: manifest.state ?? [:]) }
    }

    public func ids() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
    }

    public func remove(_ id: String) {
        FileLock.hold(lockURL) { _ = try? FileManager.default.removeItem(at: url(id)) }
    }
}

extension DataSnapshot {
    public func with(state record: MiniAppStateRecord, specs: [String: MiniAppStateSpec]?, now: Date = .now) -> DataSnapshot {
        guard let specs, !specs.isEmpty else { return self }
        var snapshot = self
        snapshot.merge(record.points(specs: specs, now: now))
        return snapshot
    }
}
