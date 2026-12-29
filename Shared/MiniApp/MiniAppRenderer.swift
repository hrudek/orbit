#if canImport(SwiftUI)
import SwiftUI
#if os(iOS)
import AppIntents
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

// Widgets use this view too, so it only uses views WidgetKit can archive (no scroll views).
public struct MiniAppView: View {
    let node: MiniAppNode
    let context: DataContext
    let tint: Color
    @State private var inputs = MiniAppInputs()

    public init(node: MiniAppNode, context: DataContext, tint: Color) {
        self.node = node
        self.context = context
        self.tint = tint
    }

    public var body: some View {
        NodeView(node: node, context: context)
            .miniAppTint(tint)
            .environment(inputs)
            .environment(\.miniAppDrawnInputs, node.drawnInputNames(in: context))
    }
}

public struct MiniAppInlineView: View {
    let node: MiniAppNode
    let context: DataContext

    public init(node: MiniAppNode, context: DataContext) {
        self.node = node
        self.context = context
    }

    public var body: some View {
        let nodes = node.visibleNodes(in: context)
        let symbol = nodes.lazy.compactMap { node, context -> String? in
            if case .symbol(let symbol) = node.content { symbol.resolvedName(in: context, isSymbol: SFSymbols.exists) } else { nil }
        }.first
        let text = nodes.compactMap { node, context -> String? in
            switch node.content {
            case .text(let text): TextTemplate.render(text.text, in: context)
            case .number(let number): context.format(number.value, as: number.format)
            default: nil
            }
        }.joined(separator: " ")
        if let symbol {
            Label(text, systemImage: symbol)
        } else {
            Text(text)
        }
    }
}

public struct MiniAppWidgetContent: View {
    let manifest: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext

    public init(manifest: MiniAppManifest, family: MiniAppWidgetFamily, context: DataContext) {
        self.manifest = manifest
        self.family = family
        self.context = context
    }

    public var body: some View {
        if let layout = manifest.widgets.layout(for: family) {
            if family == .accessoryInline {
                MiniAppInlineView(node: layout, context: context)
            } else {
                MiniAppView(node: layout, context: context, tint: manifest.tintColor)
                    .environment(\.miniAppOpensLinks, family.opensLinks)
            }
        } else if family == .accessoryInline {
            Label(manifest.name, systemImage: manifest.symbol)
        } else {
            VStack(spacing: 4) {
                Image(systemName: manifest.symbol)
                    .font(.title2)
                    .foregroundStyle(manifest.tintColor)
                if !family.isAccessory {
                    Text(manifest.name)
                        .font(.headline)
                }
            }
        }
    }
}

public struct MiniAppWidgetBackground: View {
    let tint: Color
    let fill: MiniAppFill?

    public init(tint: Color, fill: MiniAppFill? = nil) {
        self.tint = tint
        self.fill = fill
    }

    public var body: some View {
        if let fill {
            Rectangle().fill(fill.style(tint: tint))
        } else {
            ZStack {
                Rectangle().fill(.background)
                LinearGradient(colors: [tint.opacity(0.2), tint.opacity(0.05)], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

extension MiniAppFill {
    public func style(tint: Color) -> AnyShapeStyle {
        switch self {
        case .color(let color):
            AnyShapeStyle(color.color(tint: tint))
        case .gradient(let gradient):
            AnyShapeStyle(LinearGradient(colors: gradient.colors.map { $0.color(tint: tint) },
                                         startPoint: gradient.direction?.start ?? .top, endPoint: gradient.direction?.end ?? .bottom))
        }
    }
}

private extension MiniAppFill.Direction {
    var start: UnitPoint {
        switch self {
        case .vertical: .top
        case .horizontal: .leading
        case .diagonal: .topLeading
        }
    }

    var end: UnitPoint {
        switch self {
        case .vertical: .bottom
        case .horizontal: .trailing
        case .diagonal: .bottomTrailing
        }
    }
}

enum SFSymbols {
    static func exists(_ name: String) -> Bool {
        #if canImport(UIKit)
        UIImage(systemName: name) != nil
        #elseif canImport(AppKit)
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #else
        true
        #endif
    }
}

extension MiniAppManifest {
    public var tintColor: Color {
        tint.color(tint: .accentColor)
    }
}

extension MiniAppColor {
    public func color(tint: Color) -> Color {
        switch self {
        case .computed:
            tint
        case .hex(let value):
            Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
        case .named(let name):
            switch name {
            case .tint: tint
            case .primary: .primary
            case .secondary: .secondary
            case .tertiary: Color.secondary.opacity(0.6)
            case .red: .red
            case .orange: .orange
            case .yellow: .yellow
            case .green: .green
            case .mint: .mint
            case .teal: .teal
            case .cyan: .cyan
            case .blue: .blue
            case .indigo: .indigo
            case .purple: .purple
            case .pink: .pink
            case .brown: .brown
            case .gray: .gray
            case .white: .white
            case .black: .black
            }
        }
    }
}

struct NodeView: View {
    private let source: MiniAppNode
    let node: MiniAppNode
    let context: DataContext
    private let toggledBy: MiniAppTap?
    @Environment(\.miniAppTint) private var tint
    @Environment(\.miniAppOpensLinks) private var opensLinks
    @Environment(\.miniAppIsWidget) private var isWidget

    /// `toggledBy` draws the node, whatever its `when`, as one state of the toggle for that tap.
    init(node: MiniAppNode, context: DataContext, toggledBy: MiniAppTap? = nil) {
        source = node
        self.node = node.resolvingColors(in: context)
        self.context = context
        self.toggledBy = toggledBy
    }

    var body: some View {
        if let toggledBy {
            drawn(toggledBy)
        } else if context.shows(node.when) {
            let tap = opensLinks ? node.tap(in: context) : nil
            tappable(tap).layoutPriority(optional: Self.layoutPriority(of: node, in: context))
        }
    }

    @ViewBuilder private func tappable(_ tap: MiniAppTap?) -> some View {
        #if os(iOS)
        if isWidget, case .completeReminder(let id, let due, let completed)? = tap {
            Toggle(isOn: completed, intent: CompleteReminderIntent(id: id, due: due, completed: completed)) { EmptyView() }
                .toggleStyle(ReminderToggleStyle { isOn in
                    NodeView(node: source, context: isOn == completed ? context : context.settingReminder(id, completed: isOn), toggledBy: tap)
                })
                // Without it, the whole widget, a button around this, reads as a switch.
                .accessibilityRemoveTraits(.isToggle)
                .accessibilityValue("")
                // WidgetKit keeps a tapped state at its place, so the reminder that moves up would show it.
                .id(tap)
        } else {
            drawn(tap).tap(tap)
        }
        #else
        drawn(tap).tap(tap)
        #endif
    }

    private func drawn(_ tap: MiniAppTap?) -> some View {
        content.modifier(NodeModifiers(node: node, tint: tint, tap: tap))
    }

    /// A switch without its own priority passes on its drawn case's: the switch's modifiers would hide it.
    private static func layoutPriority(of node: MiniAppNode, in context: DataContext) -> Double? {
        if let priority = node.layoutPriority { return priority }
        guard case .switch(let choice) = node.content, let selected = choice.selected(in: context) else { return nil }
        return layoutPriority(of: selected, in: context)
    }

    private var accent: Color {
        node.color?.color(tint: tint) ?? tint
    }

    @ViewBuilder private var content: some View {
        switch node.content {
        case .vstack(let stack):
            VStack(alignment: stack.alignment?.horizontal ?? .center, spacing: stack.spacing.map { CGFloat($0) }) {
                children(stack)
            }
        case .hstack(let stack):
            HStack(alignment: stack.alignment?.vertical ?? .center, spacing: stack.spacing.map { CGFloat($0) }) {
                children(stack)
            }
        case .zstack(let stack):
            ZStack(alignment: stack.alignment?.alignment ?? .center) {
                children(stack)
            }
        case .text(let text):
            Text(TextTemplate.render(text.text, in: context))
                .tracking(optional: text.tracking)
                .font(text.size.map { Font.system(size: CGFloat($0), weight: text.weight?.weight, design: text.design?.design) }
                    ?? font(text.style, text.weight, design: text.design?.design))
                .monospacedDigit(text.monospacedDigit == true)
                .multilineTextAlignment(text.alignment?.textAlignment ?? .leading)
                .lineLimit(text.lineLimit)
                .minimumScaleFactor(CGFloat(text.minScale ?? 1))
        case .number(let number):
            let design = number.design?.design ?? .rounded
            Text(context.format(number.value, as: number.format ?? .number))
                .tracking(optional: number.tracking)
                .font(number.size.map { Font.system(size: CGFloat($0), weight: (number.weight ?? .semibold).weight, design: design) }
                    ?? font(number.style ?? .title, number.weight ?? .semibold, design: design))
                .monospacedDigit(number.monospacedDigit ?? true)
                .lineLimit(1)
                .minimumScaleFactor(CGFloat(number.minScale ?? 0.5))
                .contentTransition(.numericText())
        case .ring(let meter):
            RingView(fraction: context.fraction(value: meter.value, goal: meter.goal), lineWidth: meter.lineWidth ?? 10, color: accent)
                .ringSize(meter.size.map { CGFloat($0) })
        case .gauge(let gauge):
            GaugeView(gauge: gauge, context: context)
        case .progress(let meter):
            ProgressView(value: context.fraction(value: meter.value, goal: meter.goal))
                .tint(accent)
        case .symbol(let symbol):
            SymbolView(symbol: symbol, name: symbol.resolvedName(in: context, isSymbol: SFSymbols.exists), tint: tint)
                .font(symbol.size.map { Font.system(size: CGFloat($0)) } ?? font(symbol.style, nil))
                .accentable()
        case .icon(let icon):
            IconView(icon: icon, name: icon.resolvedName(in: context), tint: tint)
                .accentable()
        case .shape(let shape):
            ShapeNodeView(shape: shape, tint: tint)
        case .segmentedBar(let bar):
            SegmentedBarView(bar: bar, context: context, tint: tint)
        case .switch(let choice):
            if let selected = choice.selected(in: context) {
                AnyView(NodeView(node: selected, context: context))
            }
        case .repeat(let repeated):
            RepeatView(repeated: repeated, context: context)
        case .spacer(let spacer):
            Spacer(minLength: spacer.minLength.map { CGFloat($0) })
        case .divider:
            Divider()
        case .button(let button):
            ActionButtonView(title: TextTemplate.render(button.title, in: context), symbol: button.symbol,
                             style: button.style ?? .prominent, actions: button.actions)
        case .quickLog(let quickLog):
            QuickLogView(quickLog: quickLog, context: context)
        case .stepper(let stepper):
            StepperNodeView(stepper: stepper, context: context)
        case .toggle(let toggle):
            ToggleNodeView(toggle: toggle, context: context)
        case .field(let field):
            FieldNodeView(field: field)
        case .form(let form):
            VStack(alignment: .leading, spacing: form.spacing.map { CGFloat($0) } ?? 12) {
                ForEach(form.children.indices, id: \.self) { index in
                    AnyView(NodeView(node: form.children[index], context: context))
                }
                ActionButtonView(title: form.submitTitle, symbol: form.symbol, style: .prominent, actions: form.actions,
                                 clears: node.inputNames)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        case .unknown, .invalid:
            EmptyView()
        }
    }

    /// Only the children that show, so a hidden child leaves no spacing behind.
    private func children(_ stack: MiniAppNode.Stack) -> some View {
        ForEach(stack.children.indices.filter { context.shows(stack.children[$0].when) }, id: \.self) { index in
            AnyView(NodeView(node: stack.children[index], context: context))
        }
    }

    private func font(_ style: MiniAppTextStyle?, _ weight: MiniAppFontWeight?, design: Font.Design? = nil) -> Font? {
        guard style != nil || weight != nil || design != nil else { return nil }
        return .system(style?.textStyle ?? .body, design: design, weight: weight?.weight)
    }
}

/// A row, a column, or a grid of rows of `columns` cells. Every grid cell keeps its place: the cells after the last
/// item and items whose `when` is false are drawn invisible, so the columns line up.
private struct RepeatView: View {
    let repeated: MiniAppNode.Repeat
    let context: DataContext

    var body: some View {
        let count = repeated.count(in: context)
        let spacing = repeated.spacing.map { CGFloat($0) }
        if let columns = repeated.gridColumns {
            VStack(alignment: repeated.alignment?.horizontal ?? .center, spacing: (repeated.rowSpacing ?? repeated.spacing).map { CGFloat($0) }) {
                ForEach(0..<(count + columns - 1) / columns, id: \.self) { row in
                    HStack(alignment: repeated.alignment?.vertical ?? .center, spacing: spacing) {
                        ForEach(row * columns..<(row + 1) * columns, id: \.self) { index in
                            cell(index, count: count)
                        }
                    }
                }
            }
        } else if repeated.direction == .vertical {
            VStack(alignment: repeated.alignment?.horizontal ?? .center, spacing: spacing) { items(count) }
        } else {
            HStack(alignment: repeated.alignment?.vertical ?? .center, spacing: spacing) { items(count) }
        }
    }

    private func items(_ count: Int) -> some View {
        ForEach((0..<count).filter { context.with(index: $0).shows(repeated.item.when) }, id: \.self) { index in
            AnyView(NodeView(node: repeated.item, context: context.with(index: index)))
        }
    }

    @ViewBuilder private func cell(_ index: Int, count: Int) -> some View {
        let context = context.with(index: index)
        let view = AnyView(NodeView(node: unconditionalItem, context: context))
        if index < count && context.shows(repeated.item.when) {
            view
        } else {
            view.hidden()
        }
    }

    private var unconditionalItem: MiniAppNode {
        var item = repeated.item
        item.when = nil
        return item
    }
}

private struct SymbolView: View {
    let symbol: MiniAppNode.Symbol
    let name: String
    let tint: Color

    var body: some View {
        let image = Image(systemName: name)
        switch symbol.renderingMode ?? .monochrome {
        case .monochrome:
            image
        case .hierarchical:
            image.symbolRenderingMode(.hierarchical)
        case .multicolor:
            image.symbolRenderingMode(.multicolor)
        case .palette:
            let colors = (symbol.colors ?? []).map { $0.color(tint: tint) }
            switch colors.count {
            case 0: image
            case 1: image.symbolRenderingMode(.palette).foregroundStyle(colors[0])
            case 2: image.symbolRenderingMode(.palette).foregroundStyle(colors[0], colors[1])
            default: image.symbolRenderingMode(.palette).foregroundStyle(colors[0], colors[1], colors[2])
            }
        }
    }
}

private struct IconView: View {
    let icon: MiniAppNode.Icon
    let name: String
    let tint: Color

    var body: some View {
        let layers = MiniAppIconStore.bundled?.layers(name, weight: MiniAppIcons.weight(of: name, requested: icon.weight)) ?? []
        let size = CGFloat(icon.size ?? MiniAppNode.Icon.defaultSize)
        let inkScale = icon.matchSymbol == true ? 1 : MiniAppIcons.squareScales[name] ?? 1
        ZStack {
            ForEach(layers.indices, id: \.self) { index in
                IconShape(elements: layers[index].path, inkScale: CGFloat(inkScale))
                    .foregroundStyle(optional: icon.colors?[layers[index].role]?.color(tint: tint))
                    .opacity(layers[index].opacity)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Icon layers in the rect, shrunk by `inkScale` about the grid's center.
private struct IconShape: Shape {
    let elements: [MiniAppPathElement]
    let inkScale: CGFloat

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / CGFloat(MiniAppIcons.grid)
        let center = CGFloat(MiniAppIcons.grid) / 2
        func point(_ point: MiniAppPathElement.Point) -> CGPoint {
            CGPoint(x: rect.minX + (center + (CGFloat(point.x) - center) * inkScale) * scale,
                    y: rect.minY + (center + (CGFloat(point.y) - center) * inkScale) * scale)
        }
        var path = Path()
        for element in elements {
            switch element {
            case .move(let to): path.move(to: point(to))
            case .line(let to): path.addLine(to: point(to))
            case .quad(let to, let control): path.addQuadCurve(to: point(to), control: point(control))
            case .cubic(let to, let control1, let control2): path.addCurve(to: point(to), control1: point(control1), control2: point(control2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

private struct ShapeNodeView: View {
    let shape: MiniAppNode.Shape
    let tint: Color

    var body: some View {
        switch shape.shape {
        case .rectangle: styled(Rectangle())
        case .roundedRectangle: styled(RoundedRectangle(cornerRadius: CGFloat(shape.cornerRadius ?? 0), style: .continuous))
        case .capsule: styled(Capsule())
        case .circle: styled(Circle())
        }
    }

    private func styled(_ base: some InsettableShape) -> some View {
        base.fill(shape.fill?.style(tint: tint) ?? AnyShapeStyle(ForegroundStyle()))
            .overlay {
                if let stroke = shape.stroke {
                    base.strokeBorder(stroke.color(tint: tint), lineWidth: CGFloat(shape.lineWidth ?? 1))
                }
            }
    }
}

private struct SegmentedBarView: View {
    let bar: MiniAppNode.SegmentedBar
    let context: DataContext
    let tint: Color
    #if canImport(WidgetKit)
    @Environment(\.widgetRenderingMode) private var renderingMode
    #endif

    var body: some View {
        let shares = bar.shares(in: context)
        let height = CGFloat(bar.height ?? MiniAppNode.SegmentedBar.defaultHeight)
        let isEmpty = shares.allSatisfy { $0 == 0 }
        ZStack {
            if isEmpty, let track = bar.track {
                Rectangle()
                    .fill(track.color(tint: tint))
                    .opacity(isMonochrome ? 0.2 : 1)
            }
            ForEach(bar.segments.indices, id: \.self) { index in
                SegmentShape(index: index, shares: shares, spacing: bar.spacing ?? MiniAppNode.SegmentedBar.defaultSpacing, minLength: bar.minLength ?? 0)
                    .fill(bar.segments[index].color.color(tint: tint))
                    .opacity(isMonochrome ? MiniAppNode.SegmentedBar.monochromeOpacity(of: index, count: shares.count) : 1)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: min(bar.cornerRadius.map { CGFloat($0) } ?? .infinity, height / 2), style: .circular))
        .accessibilityElement()
        .accessibilityLabel(bar.accessibilityText(in: context))
        .accessibilityHidden(isEmpty)
    }

    private var isMonochrome: Bool {
        #if canImport(WidgetKit)
        renderingMode == .accented
        #else
        false
        #endif
    }
}

private struct SegmentShape: Shape {
    let index: Int
    let shares: [Double]
    let spacing: Double
    let minLength: Double

    func path(in rect: CGRect) -> Path {
        let pieces = MiniAppNode.SegmentedBar.pieces(shares: shares, width: Double(rect.width), spacing: spacing, minLength: minLength)
        guard let piece = pieces.first(where: { $0.index == index }) else { return Path() }
        return Path(CGRect(x: rect.minX + CGFloat(piece.start), y: rect.minY, width: CGFloat(piece.length), height: rect.height))
    }
}

#if os(iOS)
/// WidgetKit draws both states ahead of time and switches at the tap, before the intent runs.
private struct ReminderToggleStyle<Drawing: View>: ToggleStyle {
    @ViewBuilder let drawing: (Bool) -> Drawing

    func makeBody(configuration: Configuration) -> some View {
        drawing(configuration.isOn)
    }
}
#endif

private struct NodeModifiers: ViewModifier {
    let node: MiniAppNode
    let tint: Color
    let tap: MiniAppTap?

    func body(content: Content) -> some View {
        content
            .fixedSize(node.fixedSize)
            .padding(node.padding.map { CGFloat($0) } ?? 0)
            .frame(maxWidth: node.expand?.horizontal == true ? .infinity : nil, maxHeight: node.expand?.vertical == true ? .infinity : nil)
            .frame(node.frame)
            .background {
                if let stack, let fill = stack.background {
                    RoundedRectangle(cornerRadius: CGFloat(stack.cornerRadius ?? 0)).fill(fill.style(tint: tint))
                }
            }
            .foregroundStyle(optional: node.color?.color(tint: tint))
            .contentShape(for: tap)
            .offset(x: CGFloat(node.offset?.x ?? 0), y: CGFloat(node.offset?.y ?? 0))
            .opacity(node.opacity ?? 1)
    }

    private var stack: MiniAppNode.Stack? {
        switch node.content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack): stack
        default: nil
        }
    }
}

extension View {
    /// In the tinted and clear Home Screen styles, symbols take the accent color and text stays primary.
    fileprivate func accentable() -> some View {
        #if canImport(WidgetKit)
        widgetAccentable()
        #else
        self
        #endif
    }

    @ViewBuilder fileprivate func ringSize(_ size: CGFloat?) -> some View {
        #if os(watchOS)
        frame(maxWidth: size, maxHeight: size)
        #else
        frame(width: size, height: size)
        #endif
    }
}

private struct RingView: View {
    let fraction: Double
    let lineWidth: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct GaugeView: View {
    let gauge: MiniAppNode.Gauge
    let context: DataContext

    var body: some View {
        Gauge(value: context.fraction(value: gauge.value, goal: gauge.goal)) {
            EmptyView()
        } currentValueLabel: {
            VStack(spacing: 0) {
                if let symbol = gauge.symbol {
                    Image(systemName: symbol)
                }
                if let text = gauge.text {
                    Text(TextTemplate.render(text, in: context))
                        .minimumScaleFactor(0.5)
                }
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}

private extension Text {
    func tracking(optional tracking: Double?) -> Text {
        if let tracking { self.tracking(CGFloat(tracking)) } else { self }
    }
}

extension EnvironmentValues {
    @Entry var miniAppTint: Color = .accentColor
    /// Whether a tap on a component with a `link` or `completeReminder` runs it: in the Home Screen widgets that
    /// take taps per element.
    @Entry var miniAppOpensLinks = false
    /// Whether WidgetKit draws the view. Only there does a toggle with its own style take taps.
    @Entry public var miniAppIsWidget = false
}

extension View {
    public func miniAppTint(_ color: Color) -> some View {
        environment(\.miniAppTint, color).tint(color)
    }

    @ViewBuilder fileprivate func foregroundStyle(optional color: Color?) -> some View {
        if let color { foregroundStyle(color) } else { self }
    }

    /// Only a set priority: a default of 0 would hide the priority of the view inside, such as a switch's case.
    @ViewBuilder fileprivate func layoutPriority(optional priority: Double?) -> some View {
        if let priority { layoutPriority(priority) } else { self }
    }

    @ViewBuilder fileprivate func tap(_ tap: MiniAppTap?) -> some View {
        switch tap {
        case .open(let url)?:
            #if os(iOS)
            Button(intent: OpenLinkIntent(url: url)) { self }
                .buttonStyle(.plain)
            #else
            Link(destination: url) { self }
                .buttonStyle(.plain)
            #endif
        case .completeReminder(let id, let due, let completed)?:
            #if os(iOS)
            Button(intent: CompleteReminderIntent(id: id, due: due, completed: completed)) { self }
                .buttonStyle(.plain)
            #else
            self
            #endif
        case nil:
            self
        }
    }

    /// The whole frame of a component that completes a reminder takes the tap, its transparent parts too.
    @ViewBuilder fileprivate func contentShape(for tap: MiniAppTap?) -> some View {
        if case .completeReminder? = tap { contentShape(Rectangle()) } else { self }
    }

    @ViewBuilder fileprivate func monospacedDigit(_ enabled: Bool) -> some View {
        if enabled { monospacedDigit() } else { self }
    }

    @ViewBuilder fileprivate func fixedSize(_ axes: MiniAppAxes?) -> some View {
        if let axes, axes != .none { fixedSize(horizontal: axes.horizontal, vertical: axes.vertical) } else { self }
    }

    @ViewBuilder fileprivate func frame(_ frame: MiniAppFrame?) -> some View {
        if let frame {
            let alignment = frame.alignment?.alignment ?? .center
            self.frame(width: frame.width.map { CGFloat($0) }, height: frame.height.map { CGFloat($0) }, alignment: alignment)
                .frame(minWidth: frame.minWidth.map { CGFloat($0) }, maxWidth: frame.maxWidth?.points,
                       minHeight: frame.minHeight.map { CGFloat($0) }, maxHeight: frame.maxHeight?.points, alignment: alignment)
        } else {
            self
        }
    }
}

private extension MiniAppFrameLength {
    var points: CGFloat {
        switch self {
        case .points(let points): CGFloat(points)
        case .infinity: .infinity
        }
    }
}

private extension MiniAppFontDesign {
    var design: Font.Design {
        switch self {
        case .default: .default
        case .rounded: .rounded
        case .monospaced: .monospaced
        case .serif: .serif
        }
    }
}

private extension MiniAppTextStyle {
    var textStyle: Font.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption
        case .caption2: .caption2
        }
    }
}

private extension MiniAppFontWeight {
    var weight: Font.Weight {
        switch self {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        }
    }
}

private extension MiniAppAlignment {
    var horizontal: HorizontalAlignment {
        switch self {
        case .leading, .topLeading, .bottomLeading: .leading
        case .trailing, .topTrailing, .bottomTrailing: .trailing
        case .center, .top, .bottom, .firstTextBaseline: .center
        }
    }

    var vertical: VerticalAlignment {
        switch self {
        case .top, .topLeading, .topTrailing: .top
        case .bottom, .bottomLeading, .bottomTrailing: .bottom
        case .center, .leading, .trailing: .center
        case .firstTextBaseline: .firstTextBaseline
        }
    }

    var alignment: Alignment {
        Alignment(horizontal: horizontal, vertical: vertical)
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading, .topLeading, .bottomLeading: .leading
        case .trailing, .topTrailing, .bottomTrailing: .trailing
        case .center, .top, .bottom, .firstTextBaseline: .center
        }
    }
}
#endif
