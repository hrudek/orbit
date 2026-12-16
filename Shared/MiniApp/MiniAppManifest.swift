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
    public var layout: MiniAppNode
    public var widgets: MiniAppWidgets
    public var web: MiniAppWeb?

    enum CodingKeys: String, CodingKey {
        case formatVersion, id, name, symbol, tint, version, summary, dataBindings, state, layout, widgets, web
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

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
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
    case systemSmall, systemMedium, systemLarge
    case accessoryCircular, accessoryRectangular, accessoryInline

    public var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: true
        case .systemSmall, .systemMedium, .systemLarge: false
        }
    }
}

public struct MiniAppWidgets: Codable, Hashable, Sendable {
    public var systemSmall: MiniAppNode?
    public var systemMedium: MiniAppNode?
    public var systemLarge: MiniAppNode?
    public var accessoryCircular: MiniAppNode?
    public var accessoryRectangular: MiniAppNode?
    public var accessoryInline: MiniAppNode?
    /// Home Screen widget background (revision 2.2); lock screen families keep the system's. With `wallpaper`
    /// this is its fallback.
    public var background: MiniAppFill?
    /// `{"wallpaper": true}`: the calibrated Home Screen wallpaper crop behind the widget, if there is one.
    public var wallpaper: MiniAppWallpaper?
    public var unreadable: [String] = []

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

    public func layout(for family: MiniAppWidgetFamily) -> MiniAppNode? {
        switch family {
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
    public var expand: Bool?
    /// 2.2 options that were present but could not be read, so the validator can report them.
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

        public var text: String
        public var style: MiniAppTextStyle?
        public var weight: MiniAppFontWeight?
        public var alignment: MiniAppAlignment?
        public var lineLimit: Int?
        public var size: Double?
    }

    public struct Number: Codable, Hashable, Sendable {
        public var value: MiniAppOperand
        public var format: MiniAppValueFormat?
        public var style: MiniAppTextStyle?
        public var weight: MiniAppFontWeight?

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

    public struct Spacer: Codable, Hashable, Sendable {
        public var minLength: Double?

    }

    public static let empty = MiniAppNode(content: .vstack(Stack(children: [])))

    public init(content: Content, padding: Double? = nil, color: MiniAppColor? = nil, expand: Bool? = nil) {
        self.content = content
        self.padding = padding
        self.color = color
        self.expand = expand
    }

    enum CodingKeys: String, CodingKey {
        case type, padding, color, expand
    }

    private enum OptionKeys: String, CodingKey {
        case background, cornerRadius, size, renderingMode, colors, fallback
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
        expand = container.lenient(Bool.self, forKey: .expand)
        unreadable = Self.unreadableOptions(of: content, in: decoder)
    }

    private static func unreadableOptions(of content: Content, in decoder: any Decoder) -> [String] {
        guard let container = try? decoder.container(keyedBy: OptionKeys.self) else { return [] }
        let keys: [OptionKeys] = switch content {
        case .vstack, .hstack, .zstack: [.background, .cornerRadius]
        case .text: [.size]
        case .symbol: [.renderingMode, .colors, .fallback]
        default: []
        }
        return keys.filter { key in
            do {
                switch key {
                case .background: _ = try container.decodeIfPresent(MiniAppFill.self, forKey: key)
                case .cornerRadius, .size: _ = try container.decodeIfPresent(Double.self, forKey: key)
                case .renderingMode: _ = try container.decodeIfPresent(MiniAppSymbolRendering.self, forKey: key)
                case .colors: _ = try container.decodeIfPresent([MiniAppColor].self, forKey: key)
                case .fallback: _ = try container.decodeIfPresent(String.self, forKey: key)
                }
                return false
            } catch {
                return true
            }
        }.map(\.stringValue)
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
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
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
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack): try stack.encode(to: encoder)
        case .text(let text): try text.encode(to: encoder)
        case .number(let number): try number.encode(to: encoder)
        case .ring(let meter), .progress(let meter): try meter.encode(to: encoder)
        case .gauge(let gauge): try gauge.encode(to: encoder)
        case .symbol(let symbol): try symbol.encode(to: encoder)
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
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack): stack.children
        case .form(let form): form.children
        default: []
        }
    }

    public var allNodes: [MiniAppNode] {
        [self] + children.flatMap(\.allNodes)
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
        case systemSmall, systemMedium, systemLarge, accessoryCircular, accessoryRectangular, accessoryInline, background
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            systemSmall: container.lenient(MiniAppNode.self, forKey: .systemSmall),
            systemMedium: container.lenient(MiniAppNode.self, forKey: .systemMedium),
            systemLarge: container.lenient(MiniAppNode.self, forKey: .systemLarge),
            accessoryCircular: container.lenient(MiniAppNode.self, forKey: .accessoryCircular),
            accessoryRectangular: container.lenient(MiniAppNode.self, forKey: .accessoryRectangular),
            accessoryInline: container.lenient(MiniAppNode.self, forKey: .accessoryInline),
            background: container.lenient(MiniAppFill.self, forKey: .background)
        )
        if background == nil, container.contains(.background) {
            if let wallpaper = container.lenient(MiniAppWallpaper.self, forKey: .background), wallpaper.wallpaper {
                self.wallpaper = wallpaper
                background = wallpaper.fallback
            } else {
                unreadable = MiniAppWallpaper.unreadableFields(in: container, forKey: .background)
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(systemSmall, forKey: .systemSmall)
        try container.encodeIfPresent(systemMedium, forKey: .systemMedium)
        try container.encodeIfPresent(systemLarge, forKey: .systemLarge)
        try container.encodeIfPresent(accessoryCircular, forKey: .accessoryCircular)
        try container.encodeIfPresent(accessoryRectangular, forKey: .accessoryRectangular)
        try container.encodeIfPresent(accessoryInline, forKey: .accessoryInline)
        if let wallpaper {
            try container.encode(wallpaper, forKey: .background)
        } else {
            try container.encodeIfPresent(background, forKey: .background)
        }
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
            size: container.lenient(Double.self, forKey: .size)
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
            weight: container.lenient(MiniAppFontWeight.self, forKey: .weight)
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
    case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black
}

public enum MiniAppSymbolRendering: String, Codable, Sendable {
    case monochrome, hierarchical, palette, multicolor
}

/// `widgets.background` as `{"wallpaper": true, "dim": 0.2, "fallback": <fill>}`: the widget shows the part of the
/// Home Screen wallpaper behind it, cropped from a screenshot the user calibrated in Orbit, so it looks transparent.
public struct MiniAppWallpaper: Codable, Hashable, Sendable {
    public static let dimRange: ClosedRange<Double> = 0...0.6

    public var wallpaper: Bool
    /// Black overlay opacity over the crop, for contrast.
    public var dim: Double?
    /// Drawn until a crop exists for the widget's position; the default background when absent.
    public var fallback: MiniAppFill?

    public init(wallpaper: Bool = true, dim: Double? = nil, fallback: MiniAppFill? = nil) {
        self.wallpaper = wallpaper
        self.dim = dim
        self.fallback = fallback
    }

    enum CodingKeys: String, CodingKey {
        case wallpaper, dim, fallback
    }

    /// The fields of an unreadable background, relative to `widgets`: the wallpaper fields that are wrong, or the
    /// whole background when it is neither a fill nor a wallpaper object.
    static func unreadableFields<Key>(in container: KeyedDecodingContainer<Key>, forKey key: Key) -> [String] {
        guard let fields = try? container.nestedContainer(keyedBy: CodingKeys.self, forKey: key), fields.contains(.wallpaper) else {
            return ["background"]
        }
        var unreadable: [String] = []
        if (try? fields.decode(Bool.self, forKey: .wallpaper)) != true { unreadable.append("background.wallpaper") }
        if fields.contains(.dim), (try? fields.decode(Double.self, forKey: .dim)) == nil { unreadable.append("background.dim") }
        if fields.contains(.fallback), (try? fields.decode(MiniAppFill.self, forKey: .fallback)) == nil { unreadable.append("background.fallback") }
        return unreadable.isEmpty ? ["background"] : unreadable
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
}

public enum MiniAppAlignment: String, Codable, Sendable {
    case leading, center, trailing, top, bottom
    case topLeading, topTrailing, bottomLeading, bottomTrailing
}
