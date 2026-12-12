import Foundation

/// A mini-app is data, not code: this manifest is everything Orbit needs to show it in the app
/// and in widgets. The format is documented in `docs/miniapp-format.md` and specified by
/// `docs/miniapp.schema.json`.
public struct MiniAppManifest: Codable, Hashable, Sendable, Identifiable {
    /// The newest `formatVersion` this build understands.
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var id: String
    public var name: String
    public var symbol: String
    public var tint: MiniAppColor
    public var version: Int
    public var summary: String?
    /// Every data key the layouts read. Lets the host start providers and ask for permissions
    /// without walking the tree.
    public var dataBindings: [String]
    public var layout: MiniAppNode
    public var widgets: MiniAppWidgets

    enum CodingKeys: String, CodingKey {
        case formatVersion, id, name, symbol, tint, version, summary, dataBindings, layout, widgets
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        guard (1...Self.currentFormatVersion).contains(formatVersion) else {
            throw MiniAppFormatError.unsupportedFormatVersion(formatVersion)
        }
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        symbol = try container.decode(String.self, forKey: .symbol)
        tint = try container.decode(MiniAppColor.self, forKey: .tint)
        version = try container.decode(Int.self, forKey: .version)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        dataBindings = try container.decodeIfPresent([String].self, forKey: .dataBindings) ?? []
        layout = try container.decode(MiniAppNode.self, forKey: .layout)
        widgets = try container.decodeIfPresent(MiniAppWidgets.self, forKey: .widgets) ?? MiniAppWidgets()
    }

    public static func decode(_ data: Data) throws -> MiniAppManifest {
        try JSONDecoder().decode(MiniAppManifest.self, from: data)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

public enum MiniAppFormatError: Error, Equatable, CustomStringConvertible {
    case unsupportedFormatVersion(Int)
    case invalidID(String)
    case invalidColor(String)

    public var description: String {
        switch self {
        case .unsupportedFormatVersion(let version): "Unsupported formatVersion \(version)"
        case .invalidID(let id): "Invalid mini-app id \"\(id)\""
        case .invalidColor(let value): "Invalid color \"\(value)\""
        }
    }
}

// MARK: - Widgets

public enum MiniAppWidgetFamily: String, Codable, CaseIterable, Sendable {
    case systemSmall, systemMedium, systemLarge
    case accessoryCircular, accessoryRectangular, accessoryInline

    public var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: true
        case .systemSmall, .systemMedium, .systemLarge: false
        }
    }
}

/// One optional layout per widget family; a family without a layout is not offered.
public struct MiniAppWidgets: Codable, Hashable, Sendable {
    public var systemSmall: MiniAppNode?
    public var systemMedium: MiniAppNode?
    public var systemLarge: MiniAppNode?
    public var accessoryCircular: MiniAppNode?
    public var accessoryRectangular: MiniAppNode?
    public var accessoryInline: MiniAppNode?

    public subscript(family: MiniAppWidgetFamily) -> MiniAppNode? {
        switch family {
        case .systemSmall: systemSmall
        case .systemMedium: systemMedium
        case .systemLarge: systemLarge
        case .accessoryCircular: accessoryCircular
        case .accessoryRectangular: accessoryRectangular
        case .accessoryInline: accessoryInline
        }
    }

    public var families: [MiniAppWidgetFamily] {
        MiniAppWidgetFamily.allCases.filter { self[$0] != nil }
    }

    /// The layout to draw for a family: its own, else the next smaller home screen layout
    /// (a large widget can show the medium layout). Lock screen families have no fallback.
    public func layout(for family: MiniAppWidgetFamily) -> MiniAppNode? {
        switch family {
        case .systemLarge: systemLarge ?? systemMedium ?? systemSmall
        case .systemMedium: systemMedium ?? systemSmall
        default: self[family]
        }
    }
}

// MARK: - Component tree

/// One component of a layout. JSON: an object with a `type` and that type's fields, plus the
/// modifiers every component takes (`padding`, `color`, `expand`).
public struct MiniAppNode: Codable, Hashable, Sendable {
    public var content: Content
    /// Padding on all edges, in points.
    public var padding: Double?
    /// Foreground color for this component and its children.
    public var color: MiniAppColor?
    /// Fill the available width and height.
    public var expand: Bool?

    public indirect enum Content: Hashable, Sendable {
        case vstack(Stack)
        case hstack(Stack)
        case zstack(Stack)
        case text(Text)
        case number(Number)
        case ring(Meter)
        case gauge(Gauge)
        case progress(Meter)
        case symbol(Symbol)
        case spacer(Spacer)
        case divider
        /// A `type` this build does not know. Renders as nothing; the validator reports it.
        case unknown(String)

        public var type: String {
            switch self {
            case .vstack: "vstack"
            case .hstack: "hstack"
            case .zstack: "zstack"
            case .text: "text"
            case .number: "number"
            case .ring: "ring"
            case .gauge: "gauge"
            case .progress: "progress"
            case .symbol: "symbol"
            case .spacer: "spacer"
            case .divider: "divider"
            case .unknown(let type): type
            }
        }
    }

    public struct Stack: Codable, Hashable, Sendable {
        public var children: [MiniAppNode]
        public var spacing: Double?
        public var alignment: MiniAppAlignment?

    }

    /// Static text or a template: `{key}` or `{key:format}` inserts a data value,
    /// `{{` and `}}` are literal braces.
    public struct Text: Codable, Hashable, Sendable {
        public var text: String
        public var style: MiniAppTextStyle?
        public var weight: MiniAppFontWeight?
        public var alignment: MiniAppAlignment?
        public var lineLimit: Int?

    }

    /// A single large value with rounded, monospaced digits.
    public struct Number: Codable, Hashable, Sendable {
        public var value: MiniAppOperand
        public var format: MiniAppValueFormat?
        public var style: MiniAppTextStyle?
        public var weight: MiniAppFontWeight?

    }

    /// `ring` and `progress`: how far `value` is towards `goal`.
    public struct Meter: Codable, Hashable, Sendable {
        public var value: MiniAppOperand
        public var goal: MiniAppOperand
        /// Ring only: stroke width in points.
        public var lineWidth: Double?
        /// Ring only: diameter in points; without it the ring fills the space it gets.
        public var size: Double?

    }

    /// The system's circular capacity gauge, made for the lock screen.
    /// The center shows `symbol` and/or `text`.
    public struct Gauge: Codable, Hashable, Sendable {
        public var value: MiniAppOperand
        public var goal: MiniAppOperand
        public var text: String?
        public var symbol: String?

    }

    public struct Symbol: Codable, Hashable, Sendable {
        /// An SF Symbol name.
        public var name: String
        public var style: MiniAppTextStyle?
        /// Point size; overrides `style`.
        public var size: Double?

    }

    public struct Spacer: Codable, Hashable, Sendable {
        public var minLength: Double?

    }

    enum CodingKeys: String, CodingKey {
        case type, padding, color, expand
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "vstack": content = .vstack(try Stack(from: decoder))
        case "hstack": content = .hstack(try Stack(from: decoder))
        case "zstack": content = .zstack(try Stack(from: decoder))
        case "text": content = .text(try Text(from: decoder))
        case "number": content = .number(try Number(from: decoder))
        case "ring": content = .ring(try Meter(from: decoder))
        case "gauge": content = .gauge(try Gauge(from: decoder))
        case "progress": content = .progress(try Meter(from: decoder))
        case "symbol": content = .symbol(try Symbol(from: decoder))
        case "spacer": content = .spacer(try Spacer(from: decoder))
        case "divider": content = .divider
        default: content = .unknown(type)
        }
        padding = try container.decodeIfPresent(Double.self, forKey: .padding)
        color = try container.decodeIfPresent(MiniAppColor.self, forKey: .color)
        expand = try container.decodeIfPresent(Bool.self, forKey: .expand)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(content.type, forKey: .type)
        try container.encodeIfPresent(padding, forKey: .padding)
        try container.encodeIfPresent(color, forKey: .color)
        try container.encodeIfPresent(expand, forKey: .expand)
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack): try stack.encode(to: encoder)
        case .text(let text): try text.encode(to: encoder)
        case .number(let number): try number.encode(to: encoder)
        case .ring(let meter), .progress(let meter): try meter.encode(to: encoder)
        case .gauge(let gauge): try gauge.encode(to: encoder)
        case .symbol(let symbol): try symbol.encode(to: encoder)
        case .spacer(let spacer): try spacer.encode(to: encoder)
        case .divider, .unknown: break
        }
    }

    /// This node and all its descendants, depth first.
    public var allNodes: [MiniAppNode] {
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack):
            [self] + stack.children.flatMap(\.allNodes)
        default:
            [self]
        }
    }
}

// MARK: - Values

/// A number in JSON is a constant, a string is a data key (`"health.steps.today"`).
public enum MiniAppOperand: Codable, Hashable, Sendable {
    case constant(Double)
    case binding(String)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self = .constant(number)
        } else {
            self = .binding(try container.decode(String.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .constant(let number): try container.encode(number)
        case .binding(let key): try container.encode(key)
        }
    }
}

public enum MiniAppValueFormat: String, Codable, Sendable {
    /// Numbers as given, dates as date and time.
    case plain
    /// Whole number with grouping: 6.843
    case number
    /// One fraction digit: 4,2
    case decimal
    /// A fraction as percent: 0.68 → 68 %
    case percent
    /// Time of day: 14:05
    case time
    /// Short date: 12.12.2026
    case date
    /// Weekday name: Samstag
    case weekday
}

/// A named system color, `tint` (the mini-app's tint) or `#RRGGBB`.
public enum MiniAppColor: Codable, Hashable, Sendable {
    case named(Name)
    case hex(UInt32)

    public enum Name: String, Sendable {
        case tint, primary, secondary, tertiary
        case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray
        case white, black
    }

    public init(string: String) throws {
        if let name = Name(rawValue: string) {
            self = .named(name)
        } else if string.count == 7, string.hasPrefix("#"), let value = UInt32(string.dropFirst(), radix: 16) {
            self = .hex(value)
        } else {
            throw MiniAppFormatError.invalidColor(string)
        }
    }

    public var string: String {
        switch self {
        case .named(let name): name.rawValue
        case .hex(let value): "#" + String(format: "%06X", value)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        do {
            try self.init(string: string)
        } catch {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid color \"\(string)\"")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

public enum MiniAppTextStyle: String, Codable, Sendable {
    case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2
}

public enum MiniAppFontWeight: String, Codable, Sendable {
    case regular, medium, semibold, bold, heavy, black
}

public enum MiniAppAlignment: String, Codable, Sendable {
    case leading, center, trailing, top, bottom
    case topLeading, topTrailing, bottomLeading, bottomTrailing
}
