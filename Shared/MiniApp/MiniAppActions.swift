import Foundation

/// The actions a mini-app may request. The catalog itself is generated from `docs/actions.json`
/// (`Actions.generated.swift`); manifests only name actions, the app decides whether and how they run.
public enum ActionCatalog {
    public static func spec(_ id: String) -> ActionSpec? {
        specsByID[id]
    }

    public static func info(_ category: ActionCategory) -> ActionCategoryInfo {
        categories.first { $0.category == category }!
    }

    private static let specsByID = Dictionary(uniqueKeysWithValues: actions.map { ($0.id, $0) })
}

public struct ActionCategoryInfo: Hashable, Sendable {
    public var category: ActionCategory
    public var title: String
    public var symbol: String
    /// Whether the owner grants it per mini-app before the first use.
    public var needsGrant: Bool
    /// What iOS asks for, in words.
    public var permission: String
}

public enum ActionParamType: String, Sendable {
    case number, text, bool, choice, state
}

public struct ActionParamSpec: Hashable, Sendable {
    public var name: String
    public var type: ActionParamType
    public var required: Bool
    public var min: Double?
    public var max: Double?
    public var maxLength: Int?
    public var values: [String]
    public var stateKinds: [StateKind]
    public var defaultValue: ActionValue?
    /// Text that must be a link with an allowed scheme.
    public var isURL: Bool

    public init(name: String, type: ActionParamType, required: Bool = false, min: Double? = nil, max: Double? = nil,
                maxLength: Int? = nil, values: [String] = [], stateKinds: [StateKind] = [], defaultValue: ActionValue? = nil,
                isURL: Bool = false) {
        self.name = name
        self.type = type
        self.required = required
        self.min = min
        self.max = max
        self.maxLength = maxLength
        self.values = values
        self.stateKinds = stateKinds
        self.defaultValue = defaultValue
        self.isURL = isURL
    }
}

/// A Health quantity sample an action saves: `param` times `scale`, in `unit`.
public struct HealthQuantityWrite: Hashable, Sendable {
    public var typeID: String
    /// The `HKQuantityTypeIdentifier` raw value.
    public var identifier: String
    public var param: String
    public var unit: String
    public var scale: Double
}

public struct ActionSpec: Hashable, Sendable, Identifiable {
    public var id: String
    public var category: ActionCategory
    public var title: String
    /// Completes "<Mini-app> wants to: …" in the grant sheet.
    public var grantText: String
    /// Deletes or overwrites data: always confirmed before it runs.
    public var destructive: Bool
    public var params: [ActionParamSpec]
    public var health: HealthQuantityWrite?

    public init(id: String, category: ActionCategory, title: String, grantText: String, destructive: Bool,
                params: [ActionParamSpec], health: HealthQuantityWrite? = nil) {
        self.id = id
        self.category = category
        self.title = title
        self.grantText = grantText
        self.destructive = destructive
        self.params = params
        self.health = health
    }

    public func param(_ name: String) -> ActionParamSpec? {
        params.first { $0.name == name }
    }

    public var needsGrant: Bool {
        ActionCatalog.info(category).needsGrant
    }
}

public struct UnsupportedAction: Hashable, Sendable {
    public var id: String
    public var title: String
    public var reason: String
}

// MARK: - Values

/// A resolved parameter or input value.
public enum ActionValue: Codable, Hashable, Sendable {
    case number(Double)
    case text(String)
    case bool(Bool)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        }
    }

    public var number: Double? {
        switch self {
        case .number(let value): value
        // A number field holds text: "1,5" or "1.5".
        case .text(let text): Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        case .bool: nil
        }
    }

    public var text: String? {
        switch self {
        case .text(let value): value
        case .number(let value): value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
        case .bool: nil
        }
    }

    public var bool: Bool? {
        if case .bool(let value) = self { value } else { nil }
    }
}

/// A parameter in a manifest: a literal, `{"input": name}` or `{"data": key}`.
public enum ActionParamValue: Codable, Hashable, Sendable {
    case literal(ActionValue)
    case input(String)
    case data(String)

    enum CodingKeys: String, CodingKey {
        case input, data
    }

    public init(from decoder: any Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            if let name = try container.decodeIfPresent(String.self, forKey: .input) {
                self = .input(name)
                return
            }
            if let key = try container.decodeIfPresent(String.self, forKey: .data) {
                self = .data(key)
                return
            }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "expected input or data"))
        }
        self = .literal(try ActionValue(from: decoder))
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .literal(let value): try value.encode(to: encoder)
        case .input(let name):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(name, forKey: .input)
        case .data(let key):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(key, forKey: .data)
        }
    }
}

/// One action a component runs: `{"action": "health.logWater", "params": {"milliliters": 250}}`.
public struct MiniAppInvocation: Codable, Hashable, Sendable {
    public var action: String
    public var params: [String: ActionParamValue]

    public init(action: String, params: [String: ActionParamValue] = [:]) {
        self.action = action
        self.params = params
    }

    enum CodingKeys: String, CodingKey {
        case action, params
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = try container.decode(String.self, forKey: .action)
        params = try container.decodeIfPresent([String: ActionParamValue].self, forKey: .params) ?? [:]
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(action, forKey: .action)
        if !params.isEmpty { try container.encode(params, forKey: .params) }
    }
}

// MARK: - Resolving parameters

public struct ActionFailure: Error, Hashable, Sendable, CustomStringConvertible {
    public var message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { message }
}

/// Turns a manifest's invocation into checked values. The validator already rejects most mistakes;
/// this runs again right before every action because manifests come from outside the app.
public enum ActionResolver {
    public static func resolve(_ invocation: MiniAppInvocation, inputs: [String: ActionValue], context: DataContext,
                               state: [String: MiniAppStateSpec]) -> Result<(ActionSpec, [String: ActionValue]), ActionFailure> {
        guard let spec = ActionCatalog.spec(invocation.action) else {
            return .failure(ActionFailure("Unknown action \(invocation.action)"))
        }
        if let unknown = invocation.params.keys.sorted().first(where: { spec.param($0) == nil }) {
            return .failure(ActionFailure("\(spec.id) has no parameter \(unknown)"))
        }
        var values: [String: ActionValue] = [:]
        for param in spec.params {
            let raw: ActionValue? = switch invocation.params[param.name] {
            case .literal(let value): value
            case .input(let name): inputs[name]
            case .data(let key): context.value(for: key).flatMap(actionValue)
            case nil: nil
            }
            switch check(raw, param, state: state) {
            case .success(let value?): values[param.name] = value
            case .success(nil): break
            case .failure(let failure): return .failure(failure)
            }
        }
        return .success((spec, values))
    }

    private static func actionValue(_ value: DataValue) -> ActionValue? {
        switch value {
        case .number(let number): .number(number)
        case .text(let text): .text(text)
        case .date: nil
        }
    }

    /// The checked value, the default when it is missing, or nil for an optional parameter.
    static func check(_ raw: ActionValue?, _ param: ActionParamSpec,
                      state: [String: MiniAppStateSpec]) -> Result<ActionValue?, ActionFailure> {
        let label = param.name
        // An empty text field counts as missing.
        let given = raw.flatMap { value -> ActionValue? in
            if case .text(let text) = value, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            return value
        }
        guard let value = given else {
            if let defaultValue = param.defaultValue { return .success(defaultValue) }
            return param.required ? .failure(ActionFailure("\(label) is missing")) : .success(nil)
        }
        switch param.type {
        case .number:
            guard let number = value.number, number.isFinite else { return .failure(ActionFailure("\(label) must be a number")) }
            if let min = param.min, let max = param.max, !(min...max).contains(number) {
                return .failure(ActionFailure("\(label) must be between \(format(min)) and \(format(max))"))
            }
            return .success(.number(number))
        case .text:
            guard let text = value.text?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                return .failure(ActionFailure("\(label) must be text"))
            }
            if let maxLength = param.maxLength, text.count > maxLength {
                return .failure(ActionFailure("\(label) is longer than \(maxLength) characters"))
            }
            // Exactly as the schema's pattern: a lowercase allowed scheme, then a colon.
            if param.isURL {
                guard let url = URL(string: text), let scheme = url.scheme, ActionCatalog.urlSchemes.contains(scheme) else {
                    let schemes = ActionCatalog.urlSchemes.sorted().map { "\($0):" }.joined(separator: ", ")
                    return .failure(ActionFailure("\(label) must be a link starting with one of \(schemes)"))
                }
                // A web link without a host ("https:evil.com") would get a host-less grant that covers any site.
                if scheme == "http" || scheme == "https", (url.host() ?? "").isEmpty {
                    return .failure(ActionFailure("\(label) must be a web link with a host, like https://example.com"))
                }
            }
            return .success(.text(text))
        case .bool:
            guard let bool = value.bool else { return .failure(ActionFailure("\(label) must be true or false")) }
            return .success(.bool(bool))
        case .choice:
            guard case .text(let text) = value, param.values.contains(text) else {
                return .failure(ActionFailure("\(label) must be one of \(param.values.prefix(8).joined(separator: ", "))"))
            }
            return .success(.text(text))
        case .state:
            guard case .text(let name) = value, let declared = state[name] else {
                return .failure(ActionFailure("\(label) must name a declared state"))
            }
            guard param.stateKinds.contains(declared.kind) else {
                return .failure(ActionFailure("state \(name) is a \(declared.kind.rawValue), not \(param.stateKinds.map(\.rawValue).joined(separator: " or "))"))
            }
            return .success(.text(name))
        }
    }

    static func format(_ number: Double) -> String {
        ActionValue.number(number).text ?? "\(number)"
    }
}
