import Foundation

/// A mini-app is data, not code: this manifest is everything Orbit needs to show it in the app
/// and in widgets. The format is documented in `docs/miniapp-format.md` and specified by
/// `docs/miniapp.schema.json`.
public struct MiniAppManifest: Codable, Hashable, Sendable, Identifiable {
    /// The newest `formatVersion` this build understands.
    public static let currentFormatVersion = 2
    /// Web apps: `web` with an optional `layout`, or a widget-only item with neither. Version 1 manifests have no `web`.
    public static let webFormatVersion = 2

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
    /// Values the mini-app keeps on this device, read as `state.<name>`.
    public var state: [String: MiniAppStateSpec]?
    /// The full-screen app in the declarative format. A web app (formatVersion 2) may leave it out:
    /// then it is `MiniAppNode.empty`, which the Apple Watch draws as nothing.
    public var layout: MiniAppNode
    public var widgets: MiniAppWidgets
    /// The full-screen app as a web page, formatVersion 2 only. Orbit shows it instead of `layout`; a version 2
    /// manifest without it is widget-only.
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

    /// Whether Orbit shows the app as a web page.
    public var isWebApp: Bool {
        web != nil
    }

    /// Only widgets, no full-screen app: formatVersion 2 without `web` (and without `layout`).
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

// MARK: - Web

/// A web app: one self-contained HTML document (inline CSS and JS, no external files) that talks to
/// Orbit through `window.orbit`.
public struct MiniAppWeb: Codable, Hashable, Sendable {
    /// The newest `window.orbit` API this build provides. A newer value is rejected like a newer formatVersion.
    public static let currentBridgeVersion = 1
    /// Hard limit in UTF-8 bytes; the validator rejects larger pages. Generation aims for 64 KB.
    public static let maxHTMLBytes = 256 * 1024
    /// The categories a page may run actions from. Links, shortcuts, the clipboard, notifications and
    /// contacts reach outside Orbit and stay with declarative layouts; state is `orbit.state` instead.
    public static let actionCategories: Set<ActionCategory> = [.health, .calendar, .reminders]

    public var bridgeVersion: Int
    public var html: String
    /// Reserved: action ids a later bridge version may let the page run. Bridge version 1 has no way to
    /// run them; validators accept only health, calendar and reminders ids.
    public var actions: [String]
    /// Orbit's baseline stylesheet before the page's own CSS; `false` leaves the page unstyled.
    public var baseStyle: Bool?

    public init(bridgeVersion: Int = currentBridgeVersion, html: String, actions: [String] = [], baseStyle: Bool? = nil) {
        self.bridgeVersion = bridgeVersion
        self.html = html
        self.actions = actions
        self.baseStyle = baseStyle
    }

    /// Whether a page may run `id` at all.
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
        case button(Button)
        case quickLog(QuickLog)
        case stepper(Stepper)
        case toggle(Toggle)
        case field(Field)
        case form(Form)
        /// A `type` this build does not know. Renders as nothing; the validator reports it.
        case unknown(String)
        /// A known `type` whose required fields are missing or unreadable. Renders as nothing;
        /// the validator reports it.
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

        /// Runs actions, changes state or takes input: only in `layout`, never in widgets.
        public var isInteractive: Bool {
            switch self {
            case .button, .quickLog, .stepper, .toggle, .field, .form: true
            default: false
            }
        }
    }

    /// Runs `actions`, in order.
    public struct Button: Codable, Hashable, Sendable {
        public var title: String
        public var symbol: String?
        public var style: MiniAppButtonStyle?
        public var actions: [MiniAppInvocation]
    }

    /// A row with a title and a trailing button, such as "Water … +250 ml".
    public struct QuickLog: Codable, Hashable, Sendable {
        public var title: String
        public var subtitle: String?
        public var symbol: String?
        public var label: String
        public var actions: [MiniAppInvocation]
    }

    /// − and + for a number `state` or a number input `name`.
    public struct Stepper: Codable, Hashable, Sendable {
        public var title: String
        public var state: String?
        public var name: String?
        public var step: Double?
        public var min: Double?
        public var max: Double?
    }

    /// A switch for a flag `state` or a yes/no input `name`.
    public struct Toggle: Codable, Hashable, Sendable {
        public var title: String
        public var state: String?
        public var name: String?
    }

    /// A text or number input that actions read with `{"input": name}`.
    public struct Field: Codable, Hashable, Sendable {
        public var name: String
        public var label: String?
        public var placeholder: String?
        public var kind: MiniAppFieldKind?
    }

    /// Fields and a submit button.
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

    /// What a web app without `layout` has in its place.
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

    /// Never throws for a bad component: it becomes `.invalid` so the rest of the mini-app still shows.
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

    /// The direct children of stacks and forms.
    public var children: [MiniAppNode] {
        switch content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack): stack.children
        case .form(let form): form.children
        default: []
        }
    }

    /// This node and all its descendants, depth first.
    public var allNodes: [MiniAppNode] {
        [self] + children.flatMap(\.allNodes)
    }

    /// The actions this node itself runs (not its children's).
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
        case systemSmall, systemMedium, systemLarge, accessoryCircular, accessoryRectangular, accessoryInline
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            systemSmall: container.lenient(MiniAppNode.self, forKey: .systemSmall),
            systemMedium: container.lenient(MiniAppNode.self, forKey: .systemMedium),
            systemLarge: container.lenient(MiniAppNode.self, forKey: .systemLarge),
            accessoryCircular: container.lenient(MiniAppNode.self, forKey: .accessoryCircular),
            accessoryRectangular: container.lenient(MiniAppNode.self, forKey: .accessoryRectangular),
            accessoryInline: container.lenient(MiniAppNode.self, forKey: .accessoryInline)
        )
    }
}

extension MiniAppNode.Stack {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            children: try container.decode([MiniAppNode].self, forKey: .children),
            spacing: container.lenient(Double.self, forKey: .spacing),
            alignment: container.lenient(MiniAppAlignment.self, forKey: .alignment)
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
            lineLimit: container.lenient(Int.self, forKey: .lineLimit)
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
            size: container.lenient(Double.self, forKey: .size)
        )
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
    /// An optional field: nil when missing or unreadable.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        try? decodeIfPresent(type, forKey: key)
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
    /// Seconds as hours and minutes: 7 Std., 32 Min.
    case duration
    /// In the key's own display and the region's units: 4,2 km
    case unit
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
