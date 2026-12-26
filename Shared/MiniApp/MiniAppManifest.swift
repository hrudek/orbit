import Foundation

public struct MiniAppManifest: Codable, Hashable, Sendable, Identifiable {
    public static let currentFormatVersion = 2
    public static let webFormatVersion = 2

    public var formatVersion: Int
    public var id: String
    public var name: String
    public var symbol: String
    public var tint: MiniAppColor
    public var version: Int
    public var summary: String?
    public var dataBindings: [String]
    public var state: [String: MiniAppStateSpec]?
    /// Lists computed on the device (revision 2.5), read as `query.<name>.…`; see `MiniAppQueries`.
    public var queries: [String: MiniAppQuery]?
    public var layout: MiniAppNode
    public var widgets: MiniAppWidgets
    public var web: MiniAppWeb?

    enum CodingKeys: String, CodingKey {
        case formatVersion, id, name, symbol, tint, version, summary, dataBindings, state, queries, layout, widgets, web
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
        tint = container.lenient(MiniAppColor.self, forKey: .tint) ?? .named(.tint)
        version = try container.decode(Int.self, forKey: .version)
        summary = container.lenient(String.self, forKey: .summary)
        dataBindings = container.lenient([String].self, forKey: .dataBindings) ?? []
        state = container.lenient([String: MiniAppStateSpec].self, forKey: .state)
        queries = container.lenient([String: MiniAppQuery].self, forKey: .queries)
        if formatVersion >= Self.webFormatVersion {
            web = try container.decodeIfPresent(MiniAppWeb.self, forKey: .web)
            layout = try container.decodeIfPresent(MiniAppNode.self, forKey: .layout) ?? .empty
        } else {
            guard !container.contains(.web) else { throw MiniAppFormatError.webNeedsFormatVersion2 }
            web = nil
            layout = try container.decode(MiniAppNode.self, forKey: .layout)
        }
        widgets = container.lenient(MiniAppWidgets.self, forKey: .widgets) ?? MiniAppWidgets()
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(tint, forKey: .tint)
        try container.encode(version, forKey: .version)
        try container.encodeIfPresent(summary, forKey: .summary)
        try container.encode(dataBindings, forKey: .dataBindings)
        try container.encodeIfPresent(state, forKey: .state)
        try container.encodeIfPresent(queries, forKey: .queries)
        if formatVersion < Self.webFormatVersion || layout != .empty {
            try container.encode(layout, forKey: .layout)
        }
        try container.encode(widgets, forKey: .widgets)
        try container.encodeIfPresent(web, forKey: .web)
    }

    public var isWebApp: Bool {
        web != nil
    }

    public var isWidgetOnly: Bool {
        formatVersion >= Self.webFormatVersion && web == nil
    }

    public static func decode(_ data: Data) throws -> MiniAppManifest {
        try JSONDecoder().decode(MiniAppManifest.self, from: data)
    }

    public func encoded(pretty: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

public enum MiniAppFormatError: Error, Equatable, CustomStringConvertible {
    case unsupportedFormatVersion(Int)
    case unsupportedBridgeVersion(Int)
    case webNeedsFormatVersion2
    case invalidID(String)
    case invalidColor(String)

    public var description: String {
        switch self {
        case .unsupportedFormatVersion(let version): "Unsupported formatVersion \(version)"
        case .unsupportedBridgeVersion(let version): "Unsupported web.bridgeVersion \(version)"
        case .webNeedsFormatVersion2: "web needs formatVersion 2"
        case .invalidID(let id): "Invalid app id \"\(id)\""
        case .invalidColor(let value): "Invalid color \"\(value)\""
        }
    }
}

public struct MiniAppWeb: Codable, Hashable, Sendable {
    public static let currentBridgeVersion = 1
    public static let maxHTMLBytes = 256 * 1024
    public static let actionCategories: Set<ActionCategory> = [.health, .calendar, .reminders]

    public var bridgeVersion: Int
    public var html: String
    public var actions: [String]
    public var baseStyle: Bool?

    public init(bridgeVersion: Int = currentBridgeVersion, html: String, actions: [String] = [], baseStyle: Bool? = nil) {
        self.bridgeVersion = bridgeVersion
        self.html = html
        self.actions = actions
        self.baseStyle = baseStyle
    }

    public static func allows(action id: String) -> Bool {
        ActionCatalog.spec(id).map { actionCategories.contains($0.category) } ?? false
    }

    enum CodingKeys: String, CodingKey {
        case bridgeVersion, html, actions, baseStyle
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bridgeVersion = try container.decode(Int.self, forKey: .bridgeVersion)
        guard (1...Self.currentBridgeVersion).contains(bridgeVersion) else {
            throw MiniAppFormatError.unsupportedBridgeVersion(bridgeVersion)
        }
        html = try container.decode(String.self, forKey: .html)
        actions = container.lenient([String].self, forKey: .actions) ?? []
        baseStyle = container.lenient(Bool.self, forKey: .baseStyle)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bridgeVersion, forKey: .bridgeVersion)
        try container.encode(html, forKey: .html)
        if !actions.isEmpty { try container.encode(actions, forKey: .actions) }
        try container.encodeIfPresent(baseStyle, forKey: .baseStyle)
    }
}

public enum MiniAppWidgetFamily: String, Codable, CaseIterable, Sendable {
    case systemSmall, systemMedium, systemLarge, systemExtraLargePortrait
    case accessoryCircular, accessoryRectangular, accessoryInline

    public var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: true
        case .systemSmall, .systemMedium, .systemLarge, .systemExtraLargePortrait: false
        }
    }
}

public struct MiniAppWidgets: Codable, Hashable, Sendable {
    public var systemSmall: MiniAppNode?
    public var systemMedium: MiniAppNode?
    public var systemLarge: MiniAppNode?
    public var systemExtraLargePortrait: MiniAppNode?
    public var accessoryCircular: MiniAppNode?
    public var accessoryRectangular: MiniAppNode?
    public var accessoryInline: MiniAppNode?
    /// Home Screen widget background (revision 2.2); lock screen families keep the system's.
    public var background: MiniAppFill?
    /// Revision 2.9: the `flag` state that a tap which refreshes a Home Screen widget flips first.
    public var tapToggle: String?
    public var unreadable: [String] = []

    public subscript(family: MiniAppWidgetFamily) -> MiniAppNode? {
        switch family {
        case .systemSmall: systemSmall
        case .systemMedium: systemMedium
        case .systemLarge: systemLarge
        case .systemExtraLargePortrait: systemExtraLargePortrait
        case .accessoryCircular: accessoryCircular
        case .accessoryRectangular: accessoryRectangular
        case .accessoryInline: accessoryInline
        }
    }

    public var families: [MiniAppWidgetFamily] {
        MiniAppWidgetFamily.allCases.filter { self[$0] != nil }
    }

    public func layout(for family: MiniAppWidgetFamily) -> MiniAppNode? {
        switch family {
        case .systemExtraLargePortrait: systemExtraLargePortrait ?? layout(for: .systemLarge)
        case .systemLarge: systemLarge ?? systemMedium ?? systemSmall
        case .systemMedium: systemMedium ?? systemSmall
        default: self[family]
        }
    }
}

public struct MiniAppNode: Codable, Hashable, Sendable {
    public var content: Content
    public var padding: Double?
    public var color: MiniAppColor?
    public var expand: MiniAppAxes?
    public var frame: MiniAppFrame?
    public var fixedSize: MiniAppAxes?
    public var layoutPriority: Double?
    public var offset: MiniAppOffset?
    public var opacity: Double?
    /// Revision 2.6: in a Home Screen widget, a tap on the component opens this link.
    public var link: MiniAppLink?
    /// Revision 2.7: in a medium or larger Home Screen widget, a tap on the component completes the reminder whose id
    /// this expression computes.
    public var completeReminder: MiniAppExpression?
    /// Revision 2.4: the component draws only while this expression is true.
    public var when: MiniAppExpression?
    /// Options of revision 2.2 and later that were present but could not be read, so the validator can report them.
    public var unreadable: [String] = []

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
        case icon(Icon)
        case shape(Shape)
        case segmentedBar(SegmentedBar)
        case `switch`(Switch)
        case `repeat`(Repeat)
        case spacer(Spacer)
        case divider
        case button(Button)
        case quickLog(QuickLog)
        case stepper(Stepper)
        case toggle(Toggle)
        case field(Field)
        case form(Form)
        case unknown(String)
        case invalid(type: String, reason: String)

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
            case .icon: "icon"
            case .shape: "shape"
            case .segmentedBar: "segmentedBar"
            case .switch: "switch"
            case .repeat: "repeat"
            case .spacer: "spacer"
            case .divider: "divider"
            case .button: "button"
            case .quickLog: "quickLog"
            case .stepper: "stepper"
            case .toggle: "toggle"
            case .field: "field"
            case .form: "form"
            case .unknown(let type), .invalid(let type, _): type
            }
        }

        public var isInteractive: Bool {
            switch self {
            case .button, .quickLog, .stepper, .toggle, .field, .form: true
            default: false
            }
        }
    }

    public struct Button: Codable, Hashable, Sendable {
        public var title: String
        public var symbol: String?
        public var style: MiniAppButtonStyle?
        public var actions: [MiniAppInvocation]
    }

    public struct QuickLog: Codable, Hashable, Sendable {
        public var title: String
        public var subtitle: String?
        public var symbol: String?
        public var label: String
        public var actions: [MiniAppInvocation]
    }

    public struct Stepper: Codable, Hashable, Sendable {
        public var title: String
        public var state: String?
        public var name: String?
        public var step: Double?
        public var min: Double?
        public var max: Double?
    }

    public struct Toggle: Codable, Hashable, Sendable {
        public var title: String
        public var state: String?
        public var name: String?
    }

    public struct Field: Codable, Hashable, Sendable {
        public var name: String
        public var label: String?
        public var placeholder: String?
        public var kind: MiniAppFieldKind?
    }

    public struct Form: Codable, Hashable, Sendable {
        public var children: [MiniAppNode]
        public var submitTitle: String
        public var symbol: String?
        public var actions: [MiniAppInvocation]
        public var spacing: Double?
    }

    public struct Stack: Codable, Hashable, Sendable {
        public var children: [MiniAppNode]
        public var spacing: Double?
        public var alignment: MiniAppAlignment?
        public var background: MiniAppFill?
        public var cornerRadius: Double?
    }

    public struct Text: Codable, Hashable, Sendable {
        public static let sizeRange: ClosedRange<Double> = 6...120
        public static let minScaleRange: ClosedRange<Double> = 0.3...1
        public static let trackingRange: ClosedRange<Double> = -20...20

        public var text: String
        public var style: MiniAppTextStyle?
        public var weight: MiniAppFontWeight?
        public var alignment: MiniAppAlignment?
        public var lineLimit: Int?
        public var size: Double?
        public var minScale: Double?
        public var monospacedDigit: Bool?
        public var design: MiniAppFontDesign?
        /// Points added after every character (revision 2.10).
        public var tracking: Double?
    }

    public struct Number: Codable, Hashable, Sendable {
        public var value: MiniAppOperand
        public var format: MiniAppValueFormat?
        public var style: MiniAppTextStyle?
        public var weight: MiniAppFontWeight?
        public var size: Double?
        public var minScale: Double?
        public var monospacedDigit: Bool?
        public var design: MiniAppFontDesign?
        /// Points added after every character (revision 2.10).
        public var tracking: Double?
    }

    public struct Meter: Codable, Hashable, Sendable {
        public var value: MiniAppOperand
        public var goal: MiniAppOperand
        public var lineWidth: Double?
        public var size: Double?

    }

    public struct Gauge: Codable, Hashable, Sendable {
        public var value: MiniAppOperand
        public var goal: MiniAppOperand
        public var text: String?
        public var symbol: String?

    }

    public struct Symbol: Codable, Hashable, Sendable {
        public static let defaultFallback = "questionmark"

        public var name: String
        public var style: MiniAppTextStyle?
        public var size: Double?
        public var renderingMode: MiniAppSymbolRendering?
        public var colors: [MiniAppColor]?
        public var fallback: String?

        /// The data key of a dynamic name such as `{weather.symbol}`, nil for a fixed SF Symbol name.
        public var templateKey: String? {
            guard name.hasPrefix("{"), name.hasSuffix("}"), name.count > 2 else { return nil }
            return String(name.dropFirst().dropLast())
        }

        public var isTemplate: Bool {
            name.contains("{") || name.contains("}")
        }
    }

    /// A Phosphor icon or an Orbit glyph from docs/icons/icons.json, drawn from its vector layers (revision 2.3).
    public struct Icon: Codable, Hashable, Sendable {
        public static let defaultSize = 17.0
        public static let defaultFallback = "question"
        public static let sizeRange: ClosedRange<Double> = 1...2000

        public var name: String
        public var weight: MiniAppIconWeight?
        public var size: Double?
        /// Layer role to color; a layer whose role has none draws in the inherited color.
        public var colors: [String: MiniAppColor]?
        public var fallback: String?
        /// Revision 2.4: a weather glyph drawn as large as the matching SF Symbol, its ink past the square; without it
        /// the glyph shrinks until its ink fits the square.
        public var matchSymbol: Bool?

        /// The data key of a dynamic name such as `{weather.icon}`, nil for a fixed icon name.
        public var templateKey: String? {
            guard name.hasPrefix("{"), name.hasSuffix("}"), name.count > 2 else { return nil }
            return String(name.dropFirst().dropLast())
        }

        public var isTemplate: Bool {
            name.contains("{") || name.contains("}")
        }
    }

    public struct Shape: Codable, Hashable, Sendable {
        public var shape: MiniAppShapeKind
        public var fill: MiniAppFill?
        public var stroke: MiniAppColor?
        public var lineWidth: Double?
        public var cornerRadius: Double?
    }

    /// Draws the case whose text equals the value of a data key, state or (revision 2.4) expression, else `default`,
    /// else nothing.
    public struct Switch: Codable, Hashable, Sendable {
        public var value: String
        public var cases: [String: MiniAppNode]
        public var fallback: MiniAppNode?
        /// Revision 2.4: drawn when the value has no data (a key without data, an expression without a value);
        /// without it `default` is.
        public var missing: MiniAppNode?
        /// The parsed `value` when it is an expression ("=…").
        public let expression: MiniAppExpression?

        enum CodingKeys: String, CodingKey {
            case value, cases, missing
            case fallback = "default"
        }

        public init(value: String, cases: [String: MiniAppNode], fallback: MiniAppNode? = nil, missing: MiniAppNode? = nil) {
            self.value = value
            self.cases = cases
            self.fallback = fallback
            self.missing = missing
            expression = value.hasPrefix("=") ? MiniAppExpression(parsing: value) : nil
        }
    }

    /// Draws `item` `count` times with `index` 0, 1, …: in a row, a column or a grid of `columns` (revision 2.4).
    public struct Repeat: Codable, Hashable, Sendable {
        public static let countRange = 1...60

        public var count: MiniAppOperand
        public var columns: Int?
        public var direction: MiniAppRepeatDirection?
        public var spacing: Double?
        public var rowSpacing: Double?
        public var alignment: MiniAppAlignment?
        public var item: MiniAppNode

        /// The number of items to draw: the count, from 0 to 60, rounded down.
        public func count(in context: DataContext) -> Int {
            guard let value = context.number(count), value.isFinite else { return 0 }
            return Int(min(Double(Self.countRange.upperBound), max(0, value.rounded(.down))))
        }

        /// The columns of a grid, at most 60 (the validator rejects more), nil for a row or column.
        public var gridColumns: Int? {
            guard let columns, columns > 0 else { return nil }
            return min(columns, Self.countRange.upperBound)
        }

        /// The most cells any data can draw (a grid fills its last row with hidden cells) and the grid's rows, for the
        /// size limits.
        public var maximumLayout: (cells: Int, rows: Int) {
            var items = Self.countRange.upperBound
            if case .constant(let value) = count { items = Int(min(Double(items), max(0, value.rounded(.down)))) }
            guard let columns = gridColumns else { return (items, 0) }
            let rows = (items + columns - 1) / columns
            return (rows * columns, rows)
        }
    }

    public struct Spacer: Codable, Hashable, Sendable {
        public var minLength: Double?

    }

    public static let empty = MiniAppNode(content: .vstack(Stack(children: [])))

    public init(content: Content, padding: Double? = nil, color: MiniAppColor? = nil, expand: MiniAppAxes? = nil) {
        self.content = content
        self.padding = padding
        self.color = color
        self.expand = expand
    }

    enum CodingKeys: String, CodingKey {
        case type, padding, color, expand, frame, fixedSize, layoutPriority, offset, opacity, link, completeReminder, when
    }

    private enum OptionKeys: String, CodingKey {
        case expand, frame, fixedSize, layoutPriority, offset, opacity, link, completeReminder, when
        case background, cornerRadius, size, renderingMode, colors, fallback, minScale, monospacedDigit, design
        case weight, fill, stroke, lineWidth
        case tracking, segments, height, minLength, track
        case columns, direction, spacing, rowSpacing, alignment, matchSymbol
    }

    private struct NonNull: Decodable {
        private struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        init(from decoder: any Decoder) throws {
            if let object = try? decoder.container(keyedBy: Key.self) {
                for key in object.allKeys { _ = try object.decode(NonNull.self, forKey: key) }
            } else if var array = try? decoder.unkeyedContainer() {
                while !array.isAtEnd { _ = try array.decode(NonNull.self) }
            } else if try decoder.singleValueContainer().decodeNil() {
                throw DecodingError.valueNotFound(NonNull.self, .init(codingPath: decoder.codingPath, debugDescription: "null"))
            }
        }
    }

    public init(from decoder: any Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            content = .invalid(type: "", reason: "not an object")
            return
        }
        let type = container.lenient(String.self, forKey: .type) ?? ""
        do {
            content = try Self.content(type: type, from: decoder)
        } catch {
            content = .invalid(type: type, reason: Self.reason(error))
        }
        padding = container.lenient(Double.self, forKey: .padding)
        color = container.lenient(MiniAppColor.self, forKey: .color)
        expand = container.lenient(MiniAppAxes.self, forKey: .expand)
        frame = container.lenient(MiniAppFrame.self, forKey: .frame)
        fixedSize = container.lenient(MiniAppAxes.self, forKey: .fixedSize)
        layoutPriority = container.lenient(Double.self, forKey: .layoutPriority)
        offset = container.lenient(MiniAppOffset.self, forKey: .offset)
        opacity = container.lenient(Double.self, forKey: .opacity)
        link = container.lenient(MiniAppLink.self, forKey: .link)
        completeReminder = container.lenient(MiniAppExpression.self, forKey: .completeReminder)
        when = container.lenient(MiniAppExpression.self, forKey: .when)
        unreadable = Self.unreadableOptions(of: content, in: decoder)
    }

    private static func unreadableOptions(of content: Content, in decoder: any Decoder) -> [String] {
        guard let container = try? decoder.container(keyedBy: OptionKeys.self) else { return [] }
        let common: [(OptionKeys, any Decodable.Type)] = [
            (.expand, MiniAppAxes.self), (.frame, MiniAppFrame.self), (.fixedSize, MiniAppAxes.self),
            (.layoutPriority, Double.self), (.offset, MiniAppOffset.self), (.opacity, Double.self), (.link, MiniAppLink.self),
            (.completeReminder, MiniAppExpression.self), (.when, MiniAppExpression.self),
        ]
        let typography: [(OptionKeys, any Decodable.Type)] = [
            (.size, Double.self), (.minScale, Double.self), (.monospacedDigit, Bool.self), (.design, MiniAppFontDesign.self),
            (.tracking, Double.self),
        ]
        let options: [(OptionKeys, any Decodable.Type)] = switch content {
        case .vstack, .hstack, .zstack: [(.background, MiniAppFill.self), (.cornerRadius, Double.self)]
        case .text, .number: typography
        case .symbol: [(.renderingMode, MiniAppSymbolRendering.self), (.colors, [MiniAppColor].self), (.fallback, String.self)]
        case .icon: [(.weight, MiniAppIconWeight.self), (.size, Double.self), (.colors, [String: MiniAppColor].self), (.fallback, String.self),
                     (.matchSymbol, Bool.self)]
        case .shape: [(.fill, MiniAppFill.self), (.stroke, MiniAppColor.self), (.lineWidth, Double.self), (.cornerRadius, Double.self)]
        case .segmentedBar: [(.segments, [SegmentedBar.Segment].self), (.height, Double.self), (.spacing, Double.self), (.cornerRadius, Double.self),
                             (.minLength, Double.self), (.track, MiniAppColor.self)]
        case .repeat: [(.columns, Int.self), (.direction, MiniAppRepeatDirection.self), (.spacing, Double.self), (.rowSpacing, Double.self),
                       (.alignment, MiniAppAlignment.self)]
        default: []
        }
        func unreadable(_ type: any Decodable.Type, _ key: OptionKeys) -> String? {
            if let null = nullField(in: container, forKey: key) { return null }
            do {
                _ = try container.decodeIfPresent(type, forKey: key)
                return nil
            } catch {
                return field(of: error, below: container.codingPath.count) ?? key.stringValue
            }
        }
        return (common + options).compactMap { unreadable($0.1, $0.0) }
    }

    /// The first null in the option at `key`, such as `frame.width`, which `decodeIfPresent` would read as no option.
    static func nullField<Key>(in container: KeyedDecodingContainer<Key>, forKey key: Key) -> String? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return key.stringValue }
        do {
            _ = try container.decode(NonNull.self, forKey: key)
            return nil
        } catch {
            return field(of: error, below: container.codingPath.count) ?? key.stringValue
        }
    }

    /// The unreadable field inside an option, such as `frame.alignment` or `colors.main`, from the decoding error.
    private static func field(of error: any Error, below depth: Int) -> String? {
        let path: [any CodingKey]
        switch error {
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context), DecodingError.dataCorrupted(let context):
            path = context.codingPath
        case DecodingError.keyNotFound(let key, let context):
            path = context.codingPath + [key]
        default:
            return nil
        }
        guard path.count > depth else { return nil }
        return path.dropFirst(depth).enumerated().map { index, key in
            if let position = key.intValue, key.stringValue == "Index \(position)" { return "[\(position)]" }
            return index == 0 ? key.stringValue : ".\(key.stringValue)"
        }.joined()
    }

    private static func content(type: String, from decoder: any Decoder) throws -> Content {
        switch type {
        case "vstack": .vstack(try Stack(from: decoder))
        case "hstack": .hstack(try Stack(from: decoder))
        case "zstack": .zstack(try Stack(from: decoder))
        case "text": .text(try Text(from: decoder))
        case "number": .number(try Number(from: decoder))
        case "ring": .ring(try Meter(from: decoder))
        case "gauge": .gauge(try Gauge(from: decoder))
        case "progress": .progress(try Meter(from: decoder))
        case "symbol": .symbol(try Symbol(from: decoder))
        case "icon": .icon(try Icon(from: decoder))
        case "shape": .shape(try Shape(from: decoder))
        case "segmentedBar": .segmentedBar(try SegmentedBar(from: decoder))
        case "switch": .switch(try Switch(from: decoder))
        case "repeat": .repeat(try Repeat(from: decoder))
        case "spacer": .spacer(try Spacer(from: decoder))
        case "divider": .divider
        case "button": .button(try Button(from: decoder))
        case "quickLog": .quickLog(try QuickLog(from: decoder))
        case "stepper": .stepper(try Stepper(from: decoder))
        case "toggle": .toggle(try Toggle(from: decoder))
        case "field": .field(try Field(from: decoder))
        case "form": .form(try Form(from: decoder))
        case "": throw DecodingError.keyNotFound(CodingKeys.type, .init(codingPath: decoder.codingPath, debugDescription: ""))
        default: .unknown(type)
        }
    }

    private static func reason(_ error: any Error) -> String {
        switch error {
        case DecodingError.keyNotFound(let key, _): "missing \(key.stringValue)"
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context), DecodingError.dataCorrupted(let context):
            "unreadable \(context.codingPath.last?.stringValue ?? "value")"
        default: "\(error)"
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(content.type, forKey: .type)
        try container.encodeIfPresent(padding, forKey: .padding)
        try container.encodeIfPresent(color, forKey: .color)
        try container.encodeIfPresent(expand, forKey: .expand)
        try container.encodeIfPresent(frame, forKey: .frame)
        try container.encodeIfPresent(fixedSize, forKey: .fixedSize)
        try container.encodeIfPresent(layoutPriority, forKey: .layoutPriority)
        try container.encodeIfPresent(offset, forKey: .offset)
        try container.encodeIfPresent(opacity, forKey: .opacity)
        try container.encodeIfPresent(link, forKey: .link)
        try container.encodeIfPresent(completeReminder, forKey: .completeReminder)
        try container.encodeIfPresent(when, forKey: .when)
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack): try stack.encode(to: encoder)
        case .text(let text): try text.encode(to: encoder)
        case .number(let number): try number.encode(to: encoder)
        case .ring(let meter), .progress(let meter): try meter.encode(to: encoder)
        case .gauge(let gauge): try gauge.encode(to: encoder)
        case .symbol(let symbol): try symbol.encode(to: encoder)
        case .icon(let icon): try icon.encode(to: encoder)
        case .shape(let shape): try shape.encode(to: encoder)
        case .segmentedBar(let bar): try bar.encode(to: encoder)
        case .switch(let choice): try choice.encode(to: encoder)
        case .repeat(let repeated): try repeated.encode(to: encoder)
        case .spacer(let spacer): try spacer.encode(to: encoder)
        case .button(let button): try button.encode(to: encoder)
        case .quickLog(let quickLog): try quickLog.encode(to: encoder)
        case .stepper(let stepper): try stepper.encode(to: encoder)
        case .toggle(let toggle): try toggle.encode(to: encoder)
        case .field(let field): try field.encode(to: encoder)
        case .form(let form): try form.encode(to: encoder)
        case .divider, .unknown, .invalid: break
        }
    }

    public var children: [MiniAppNode] {
        nested.map(\.node)
    }

    /// The components directly inside this one, with their path relative to it: `children[0]`, `cases.rain`, `default`.
    public var nested: [(path: String, node: MiniAppNode)] {
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack): stack.children.enumerated().map { ("children[\($0.offset)]", $0.element) }
        case .form(let form): form.children.enumerated().map { ("children[\($0.offset)]", $0.element) }
        case .switch(let choice): choice.nested
        case .repeat(let repeated): [("item", repeated.item)]
        default: []
        }
    }

    /// This component and the ones inside it that show with the given data, each with the data it draws with: a
    /// switch contributes only its drawn case, a repeat its items, and a component whose `when` is false nothing.
    public func visibleNodes(in context: DataContext) -> [(node: MiniAppNode, context: DataContext)] {
        guard context.shows(when) else { return [] }
        switch content {
        case .switch(let choice):
            return choice.selected(in: context)?.visibleNodes(in: context) ?? []
        case .repeat(let repeated):
            return (0..<repeated.count(in: context)).flatMap { repeated.item.visibleNodes(in: context.with(index: $0)) }
        default:
            return [(self, context)] + children.flatMap { $0.visibleNodes(in: context) }
        }
    }

    /// The name of this field, stepper or toggle input.
    public var inputName: String? {
        switch content {
        case .field(let field): field.name
        case .stepper(let stepper): stepper.name
        case .toggle(let toggle): toggle.name
        default: nil
        }
    }

    /// The inputs drawn with the given data; a hidden one gives its action no value.
    public func drawnInputNames(in context: DataContext) -> Set<String> {
        Set(visibleNodes(in: context).compactMap(\.node.inputName))
    }

    public var allNodes: [MiniAppNode] {
        var nodes: [MiniAppNode] = []
        func add(_ node: MiniAppNode) {
            nodes.append(node)
            node.children.forEach(add)
        }
        add(self)
        return nodes
    }

    /// How often this component's own fields change with the clock alone (revision 2.4): `when`, operands,
    /// templates, a computed switch value, repeat count, computed colors and a computed link.
    public var clock: MiniAppExpression.Clock {
        var found = when.map { [$0.clock] } ?? []
        if case .computed(let expression)? = link { found.append(expression.clock) }
        func add(_ operand: MiniAppOperand) {
            if case .expression(let expression) = operand { found.append(expression.clock) }
        }
        func add(_ text: String?) {
            if let text, let template = TextTemplate.parsed(text) { found.append(template.clock) }
        }
        switch content {
        case .text(let text): add(text.text)
        case .number(let number): add(number.value)
        case .ring(let meter), .progress(let meter): add(meter.value); add(meter.goal)
        case .gauge(let gauge): add(gauge.value); add(gauge.goal); add(gauge.text)
        case .segmentedBar(let bar): for segment in bar.segments { add(segment.value); add(segment.label) }
        case .switch(let choice): found += choice.expression.map { [$0.clock] } ?? []
        case .repeat(let repeated): add(repeated.count)
        case .button(let button): add(button.title)
        case .quickLog(let quickLog): add(quickLog.title); add(quickLog.subtitle)
        case .stepper(let stepper): add(stepper.title)
        case .toggle(let toggle): add(toggle.title)
        default: break
        }
        return (found + computedColors.map(\.expression.clock)).max() ?? .none
    }

    /// The computed colors of `color`, a stack's `background`, a shape's `fill` and `stroke` and a segmented
    /// bar's segments and `track`, with their fields.
    public var computedColors: [(field: String, expression: MiniAppExpression)] {
        var found: [(String, MiniAppExpression)] = []
        if case .computed(let expression)? = color { found.append(("color", expression)) }
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack):
            if case .color(.computed(let expression))? = stack.background { found.append(("background", expression)) }
        case .shape(let shape):
            if case .color(.computed(let expression))? = shape.fill { found.append(("fill", expression)) }
            if case .computed(let expression)? = shape.stroke { found.append(("stroke", expression)) }
        case .segmentedBar(let bar):
            for (index, segment) in bar.segments.enumerated() {
                if case .computed(let expression) = segment.color { found.append(("segments[\(index)].color", expression)) }
            }
            if case .computed(let expression)? = bar.track { found.append(("track", expression)) }
        default: break
        }
        return found
    }

    /// The node with its computed colors worked out; one that computes no color draws in the default color.
    public func resolvingColors(in context: DataContext) -> MiniAppNode {
        guard !computedColors.isEmpty else { return self }
        var node = self
        node.color = color?.resolved(in: context)
        switch content {
        case .vstack(var stack):
            stack.background = stack.background?.resolved(in: context)
            node.content = .vstack(stack)
        case .hstack(var stack):
            stack.background = stack.background?.resolved(in: context)
            node.content = .hstack(stack)
        case .zstack(var stack):
            stack.background = stack.background?.resolved(in: context)
            node.content = .zstack(stack)
        case .shape(var shape):
            shape.fill = shape.fill?.resolved(in: context)
            shape.stroke = shape.stroke?.resolved(in: context)
            node.content = .shape(shape)
        case .segmentedBar(var bar):
            for index in bar.segments.indices { bar.segments[index].color = bar.segments[index].color.resolved(in: context) ?? .named(.tint) }
            bar.track = bar.track?.resolved(in: context)
            node.content = .segmentedBar(bar)
        default: break
        }
        return node
    }

    public var invocations: [MiniAppInvocation] {
        switch content {
        case .button(let button): button.actions
        case .quickLog(let quickLog): quickLog.actions
        case .form(let form): form.actions
        default: []
        }
    }
}

extension MiniAppWidgets {
    enum CodingKeys: String, CodingKey {
        case systemSmall, systemMedium, systemLarge, systemExtraLargePortrait
        case accessoryCircular, accessoryRectangular, accessoryInline, background, tapToggle
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            systemSmall: container.lenient(MiniAppNode.self, forKey: .systemSmall),
            systemMedium: container.lenient(MiniAppNode.self, forKey: .systemMedium),
            systemLarge: container.lenient(MiniAppNode.self, forKey: .systemLarge),
            systemExtraLargePortrait: container.lenient(MiniAppNode.self, forKey: .systemExtraLargePortrait),
            accessoryCircular: container.lenient(MiniAppNode.self, forKey: .accessoryCircular),
            accessoryRectangular: container.lenient(MiniAppNode.self, forKey: .accessoryRectangular),
            accessoryInline: container.lenient(MiniAppNode.self, forKey: .accessoryInline),
            background: container.lenient(MiniAppFill.self, forKey: .background),
            tapToggle: container.lenient(String.self, forKey: .tapToggle)
        )
        if tapToggle == nil, container.contains(.tapToggle) { unreadable = ["tapToggle"] }
        guard container.contains(.background) else { return }
        if let legacy = container.lenient(LegacyWallpaperBackground.self, forKey: .background) {
            background = legacy.fallback
        } else if background == nil || MiniAppNode.nullField(in: container, forKey: .background) != nil {
            unreadable.append("background")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(systemSmall, forKey: .systemSmall)
        try container.encodeIfPresent(systemMedium, forKey: .systemMedium)
        try container.encodeIfPresent(systemLarge, forKey: .systemLarge)
        try container.encodeIfPresent(systemExtraLargePortrait, forKey: .systemExtraLargePortrait)
        try container.encodeIfPresent(accessoryCircular, forKey: .accessoryCircular)
        try container.encodeIfPresent(accessoryRectangular, forKey: .accessoryRectangular)
        try container.encodeIfPresent(accessoryInline, forKey: .accessoryInline)
        try container.encodeIfPresent(background, forKey: .background)
        try container.encodeIfPresent(tapToggle, forKey: .tapToggle)
    }
}

extension MiniAppNode.Stack {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            children: try container.decode([MiniAppNode].self, forKey: .children),
            spacing: container.lenient(Double.self, forKey: .spacing),
            alignment: container.lenient(MiniAppAlignment.self, forKey: .alignment),
            background: container.lenient(MiniAppFill.self, forKey: .background),
            cornerRadius: container.lenient(Double.self, forKey: .cornerRadius)
        )
    }
}

extension MiniAppNode.Text {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            text: try container.decode(String.self, forKey: .text),
            style: container.lenient(MiniAppTextStyle.self, forKey: .style),
            weight: container.lenient(MiniAppFontWeight.self, forKey: .weight),
            alignment: container.lenient(MiniAppAlignment.self, forKey: .alignment),
            lineLimit: container.lenient(Int.self, forKey: .lineLimit),
            size: container.lenient(Double.self, forKey: .size),
            minScale: container.lenient(Double.self, forKey: .minScale),
            monospacedDigit: container.lenient(Bool.self, forKey: .monospacedDigit),
            design: container.lenient(MiniAppFontDesign.self, forKey: .design),
            tracking: container.lenient(Double.self, forKey: .tracking)
        )
    }
}

extension MiniAppNode.Number {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            value: try container.decode(MiniAppOperand.self, forKey: .value),
            format: container.lenient(MiniAppValueFormat.self, forKey: .format),
            style: container.lenient(MiniAppTextStyle.self, forKey: .style),
            weight: container.lenient(MiniAppFontWeight.self, forKey: .weight),
            size: container.lenient(Double.self, forKey: .size),
            minScale: container.lenient(Double.self, forKey: .minScale),
            monospacedDigit: container.lenient(Bool.self, forKey: .monospacedDigit),
            design: container.lenient(MiniAppFontDesign.self, forKey: .design),
            tracking: container.lenient(Double.self, forKey: .tracking)
        )
    }
}

extension MiniAppNode.Meter {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            value: try container.decode(MiniAppOperand.self, forKey: .value),
            goal: try container.decode(MiniAppOperand.self, forKey: .goal),
            lineWidth: container.lenient(Double.self, forKey: .lineWidth),
            size: container.lenient(Double.self, forKey: .size)
        )
    }
}

extension MiniAppNode.Gauge {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            value: try container.decode(MiniAppOperand.self, forKey: .value),
            goal: try container.decode(MiniAppOperand.self, forKey: .goal),
            text: container.lenient(String.self, forKey: .text),
            symbol: container.lenient(String.self, forKey: .symbol)
        )
    }
}

extension MiniAppNode.Symbol {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decode(String.self, forKey: .name),
            style: container.lenient(MiniAppTextStyle.self, forKey: .style),
            size: container.lenient(Double.self, forKey: .size),
            renderingMode: container.lenient(MiniAppSymbolRendering.self, forKey: .renderingMode),
            colors: container.lenient([MiniAppColor].self, forKey: .colors),
            fallback: container.lenient(String.self, forKey: .fallback)
        )
    }
}

extension MiniAppNode.Symbol {
    /// The SF Symbol to draw: the fixed name, or the value of `{key}` when `isSymbol` accepts it, else the fallback.
    public func resolvedName(in context: DataContext, isSymbol: (String) -> Bool) -> String {
        guard isTemplate else { return name }
        if let key = templateKey, case .text(let value)? = context.value(for: key), isSymbol(value) { return value }
        return fallback ?? Self.defaultFallback
    }
}

extension MiniAppNode.Icon {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decode(String.self, forKey: .name),
            weight: container.lenient(MiniAppIconWeight.self, forKey: .weight),
            size: container.lenient(Double.self, forKey: .size),
            colors: container.lenient([String: MiniAppColor].self, forKey: .colors),
            fallback: container.lenient(String.self, forKey: .fallback),
            matchSymbol: container.lenient(Bool.self, forKey: .matchSymbol)
        )
    }

    /// The icon to draw: the fixed name, or the value of `{key}` when it names an icon, else the fallback.
    public func resolvedName(in context: DataContext) -> String {
        guard isTemplate else { return name }
        if let key = templateKey, case .text(let value)? = context.value(for: key), MiniAppIcons.exists(value) { return value }
        return fallback ?? Self.defaultFallback
    }
}

extension MiniAppNode.Shape {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            shape: try container.decode(MiniAppShapeKind.self, forKey: .shape),
            fill: container.lenient(MiniAppFill.self, forKey: .fill),
            stroke: container.lenient(MiniAppColor.self, forKey: .stroke),
            lineWidth: container.lenient(Double.self, forKey: .lineWidth),
            cornerRadius: container.lenient(Double.self, forKey: .cornerRadius)
        )
    }
}

extension MiniAppNode.Switch {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            value: try container.decode(String.self, forKey: .value),
            cases: try container.decode([String: MiniAppNode].self, forKey: .cases),
            fallback: (try? container.decodeNil(forKey: .fallback)) == true
                ? MiniAppNode(content: .invalid(type: "", reason: "not an object"))
                : container.lenient(MiniAppNode.self, forKey: .fallback),
            missing: (try? container.decodeNil(forKey: .missing)) == true
                ? MiniAppNode(content: .invalid(type: "", reason: "not an object"))
                : container.lenient(MiniAppNode.self, forKey: .missing)
        )
    }

    /// The value as text: text as is, a whole number up to 2^53 in digits without decimals, nil when there is none.
    public func text(in context: DataContext) -> String? {
        if let expression {
            return expression.evaluate(in: context).map { MiniAppExpression.plainText($0, timeZone: context.timeZone) }
        }
        return switch context.value(for: value) {
        case .text(let text): text
        case .number(let number): if number.magnitude <= 0x1p53, let whole = Int64(exactly: number) { String(whole) } else { String(number) }
        case .date(let date): date.formatted(.iso8601)
        case nil: nil
        }
    }

    /// The matching case, else `default`; `missing` instead when there is no value and the switch has one.
    public func selected(in context: DataContext) -> MiniAppNode? {
        guard let text = text(in: context) else { return missing ?? fallback }
        return cases[text] ?? fallback
    }

    /// The cases, `default` and `missing` with their paths.
    public var nested: [(String, MiniAppNode)] {
        cases.sorted { $0.key < $1.key }.map { ("cases.\($0.key)", $0.value) } + (fallback.map { [("default", $0)] } ?? [])
            + (missing.map { [("missing", $0)] } ?? [])
    }
}

extension MiniAppNode.Repeat {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            count: try container.decode(MiniAppOperand.self, forKey: .count),
            columns: container.lenient(Int.self, forKey: .columns),
            direction: container.lenient(MiniAppRepeatDirection.self, forKey: .direction),
            spacing: container.lenient(Double.self, forKey: .spacing),
            rowSpacing: container.lenient(Double.self, forKey: .rowSpacing),
            alignment: container.lenient(MiniAppAlignment.self, forKey: .alignment),
            item: try container.decode(MiniAppNode.self, forKey: .item)
        )
    }
}

public enum MiniAppRepeatDirection: String, Codable, Sendable {
    case horizontal, vertical
}

extension MiniAppNode.Spacer {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(minLength: container.lenient(Double.self, forKey: .minLength))
    }
}

extension MiniAppNode.Button {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            title: try container.decode(String.self, forKey: .title),
            symbol: container.lenient(String.self, forKey: .symbol),
            style: container.lenient(MiniAppButtonStyle.self, forKey: .style),
            actions: try container.decode([MiniAppInvocation].self, forKey: .actions)
        )
    }
}

extension MiniAppNode.QuickLog {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            title: try container.decode(String.self, forKey: .title),
            subtitle: container.lenient(String.self, forKey: .subtitle),
            symbol: container.lenient(String.self, forKey: .symbol),
            label: try container.decode(String.self, forKey: .label),
            actions: try container.decode([MiniAppInvocation].self, forKey: .actions)
        )
    }
}

extension MiniAppNode.Stepper {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            title: try container.decode(String.self, forKey: .title),
            state: container.lenient(String.self, forKey: .state),
            name: container.lenient(String.self, forKey: .name),
            step: container.lenient(Double.self, forKey: .step),
            min: container.lenient(Double.self, forKey: .min),
            max: container.lenient(Double.self, forKey: .max)
        )
    }
}

extension MiniAppNode.Toggle {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            title: try container.decode(String.self, forKey: .title),
            state: container.lenient(String.self, forKey: .state),
            name: container.lenient(String.self, forKey: .name)
        )
    }
}

extension MiniAppNode.Field {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try container.decode(String.self, forKey: .name),
            label: container.lenient(String.self, forKey: .label),
            placeholder: container.lenient(String.self, forKey: .placeholder),
            kind: container.lenient(MiniAppFieldKind.self, forKey: .kind)
        )
    }
}

extension MiniAppNode.Form {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            children: try container.decode([MiniAppNode].self, forKey: .children),
            submitTitle: try container.decode(String.self, forKey: .submitTitle),
            symbol: container.lenient(String.self, forKey: .symbol),
            actions: try container.decode([MiniAppInvocation].self, forKey: .actions),
            spacing: container.lenient(Double.self, forKey: .spacing)
        )
    }
}

public enum MiniAppButtonStyle: String, Codable, Sendable {
    case prominent, bordered, plain
}

public enum MiniAppFieldKind: String, Codable, Sendable {
    case text, number
}

extension KeyedDecodingContainer {
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        try? decodeIfPresent(type, forKey: key)
    }
}

/// A number, a data key, or (revision 2.4) an expression: a string starting with "=".
public enum MiniAppOperand: Codable, Hashable, Sendable {
    case constant(Double)
    case binding(String)
    case expression(MiniAppExpression)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self = .constant(number)
        } else {
            let text = try container.decode(String.self)
            self = text.hasPrefix("=") ? .expression(MiniAppExpression(parsing: text)) : .binding(text)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .constant(let number): try container.encode(number)
        case .binding(let key): try container.encode(key)
        case .expression(let expression): try container.encode(expression.source)
        }
    }
}

public enum MiniAppValueFormat: String, Codable, CaseIterable, Sendable {
    case plain
    case number
    case decimal
    case percent
    case time
    case date
    case weekday
    case duration
    case unit
}

public enum MiniAppColor: Codable, Hashable, Sendable {
    case named(Name)
    case hex(UInt32)
    /// Revision 2.4: an expression that computes a color name or #RRGGBB, in `color`, a stack's `background`, a
    /// shape's `fill` and `stroke` and a segmented bar's segments and `track`.
    case computed(MiniAppExpression)

    public static let computedOnly = "a computed color works only in color, a stack's background, a shape's fill and stroke and a segmented bar's segments and track"

    public enum Name: String, Sendable {
        case tint, primary, secondary, tertiary
        case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray
        case white, black
    }

    public init(string: String) throws {
        if string.hasPrefix("=") {
            self = .computed(MiniAppExpression(parsing: string))
        } else if let name = Name(rawValue: string) {
            self = .named(name)
        } else if string.count == 7, string.hasPrefix("#"), string.dropFirst().allSatisfy(\.isHexDigit), let value = UInt32(string.dropFirst(), radix: 16) {
            self = .hex(value)
        } else {
            throw MiniAppFormatError.invalidColor(string)
        }
    }

    public var string: String {
        switch self {
        case .named(let name): name.rawValue
        case .hex(let value): "#" + String(format: "%06X", value)
        case .computed(let expression): expression.source
        }
    }

    /// The color itself; a computed one's value when it is a color name or #RRGGBB, else nil (the default color).
    public func resolved(in context: DataContext) -> MiniAppColor? {
        guard case .computed(let expression) = self else { return self }
        guard case .text(let text)? = expression.evaluate(in: context), !text.hasPrefix("=") else { return nil }
        return try? MiniAppColor(string: text)
    }

    public var isComputed: Bool {
        if case .computed = self { true } else { false }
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
    case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black
}

public enum MiniAppSymbolRendering: String, Codable, Sendable {
    case monochrome, hierarchical, palette, multicolor
}

public enum MiniAppFontDesign: String, Codable, Sendable {
    case `default`, rounded, monospaced, serif
}

public enum MiniAppShapeKind: String, Codable, Sendable {
    case rectangle, roundedRectangle, capsule, circle
}

/// `true` for both axes, `"horizontal"` or `"vertical"` for one; `false` for none (revision 2.3, `expand` was a bool).
public enum MiniAppAxes: Codable, Hashable, Sendable {
    case none, horizontal, vertical, both

    public var horizontal: Bool { self == .both || self == .horizontal }
    public var vertical: Bool { self == .both || self == .vertical }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = flag ? .both : .none
            return
        }
        switch try container.decode(String.self) {
        case "horizontal": self = .horizontal
        case "vertical": self = .vertical
        case let other: throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid axes \"\(other)\"")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .none: try container.encode(false)
        case .both: try container.encode(true)
        case .horizontal: try container.encode("horizontal")
        case .vertical: try container.encode("vertical")
        }
    }
}

/// SwiftUI's `.frame(...)` (revision 2.3): fixed or minimum and maximum sizes, `"infinity"` to fill.
public struct MiniAppFrame: Codable, Hashable, Sendable {
    public static let range: ClosedRange<Double> = 0...2000

    public var width: Double?
    public var height: Double?
    public var minWidth: Double?
    public var maxWidth: MiniAppFrameLength?
    public var minHeight: Double?
    public var maxHeight: MiniAppFrameLength?
    public var alignment: MiniAppAlignment?

    public init(width: Double? = nil, height: Double? = nil, minWidth: Double? = nil, maxWidth: MiniAppFrameLength? = nil,
                minHeight: Double? = nil, maxHeight: MiniAppFrameLength? = nil, alignment: MiniAppAlignment? = nil) {
        self.width = width
        self.height = height
        self.minWidth = minWidth
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.alignment = alignment
    }

    /// The point values with their field names, for range checks.
    public var lengths: [(field: String, value: Double)] {
        let fixed: [(String, Double?)] = [("width", width), ("height", height), ("minWidth", minWidth), ("minHeight", minHeight)]
        let maximums: [(String, MiniAppFrameLength?)] = [("maxWidth", maxWidth), ("maxHeight", maxHeight)]
        return fixed.compactMap { field, value in value.map { (field, $0) } } + maximums.compactMap { field, value in
            if case .points(let points)? = value { (field, points) } else { nil }
        }
    }
}

public enum MiniAppFrameLength: Codable, Hashable, Sendable {
    case points(Double)
    case infinity

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let points = try? container.decode(Double.self) {
            self = .points(points)
        } else if try container.decode(String.self) == "infinity" {
            self = .infinity
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a number or \"infinity\"")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .points(let points): try container.encode(points)
        case .infinity: try container.encode("infinity")
        }
    }
}

public struct MiniAppOffset: Codable, Hashable, Sendable {
    public var x: Double?
    public var y: Double?

    public init(x: Double? = nil, y: Double? = nil) {
        self.x = x
        self.y = y
    }
}

/// The removed `widgets.background` form `{"wallpaper": true, "fallback": <fill>}`. Stored manifests may still have
/// it; it reads as its fallback, or as no background.
private struct LegacyWallpaperBackground: Decodable {
    let fallback: MiniAppFill?

    enum CodingKeys: String, CodingKey {
        case wallpaper, fallback
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(Bool.self, forKey: .wallpaper) else {
            throw DecodingError.dataCorruptedError(forKey: .wallpaper, in: container, debugDescription: "Expected true")
        }
        fallback = container.lenient(MiniAppFill.self, forKey: .fallback)
    }
}

/// A solid color or a linear gradient, for widget and stack backgrounds (revision 2.2).
public enum MiniAppFill: Codable, Hashable, Sendable {
    case color(MiniAppColor)
    case gradient(Gradient)

    public static let gradientColors: ClosedRange<Int> = 2...4

    public struct Gradient: Codable, Hashable, Sendable {
        public var colors: [MiniAppColor]
        public var direction: Direction?

        public init(colors: [MiniAppColor], direction: Direction? = nil) {
            self.colors = colors
            self.direction = direction
        }
    }

    public enum Direction: String, Codable, Sendable {
        case vertical, horizontal, diagonal
    }

    public init(from decoder: any Decoder) throws {
        if let color = try? MiniAppColor(from: decoder) {
            self = .color(color)
        } else {
            self = .gradient(try Gradient(from: decoder))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .color(let color): try color.encode(to: encoder)
        case .gradient(let gradient): try gradient.encode(to: encoder)
        }
    }

    /// The fill with a computed color worked out; nil when it computes no color.
    public func resolved(in context: DataContext) -> MiniAppFill? {
        guard case .color(let color) = self, color.isComputed else { return self }
        return color.resolved(in: context).map(MiniAppFill.color)
    }
}

public enum MiniAppAlignment: String, Codable, Sendable {
    case leading, center, trailing, top, bottom
    case topLeading, topTrailing, bottomLeading, bottomTrailing
    /// Only in an `hstack` (revision 2.10).
    case firstTextBaseline
}
