#if canImport(SwiftUI)
import SwiftUI

/// Renders a mini-app component tree. The same view draws the app screen and every widget family,
/// so it only uses views WidgetKit can archive (no scroll views). Interactive components run only
/// where the app sets `miniAppActions`; elsewhere they draw disabled.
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
    }
}

/// Inline widgets show one line: the first symbol and all text of the layout.
public struct MiniAppInlineView: View {
    let node: MiniAppNode
    let context: DataContext

    public init(node: MiniAppNode, context: DataContext) {
        self.node = node
        self.context = context
    }

    public var body: some View {
        let nodes = node.allNodes
        let symbol = nodes.lazy.compactMap { node -> String? in
            if case .symbol(let symbol) = node.content { symbol.name } else { nil }
        }.first
        let text = nodes.compactMap { node -> String? in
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

/// A mini-app's widget for one family, as the widget extension and the app's preview draw it.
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

/// The home screen widget background: the system background washed with the mini-app's tint.
public struct MiniAppWidgetBackground: View {
    let tint: Color

    public init(tint: Color) {
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Rectangle().fill(.background)
            LinearGradient(colors: [tint.opacity(0.2), tint.opacity(0.05)], startPoint: .top, endPoint: .bottom)
        }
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

private struct NodeView: View {
    let node: MiniAppNode
    let context: DataContext
    @Environment(\.miniAppTint) private var tint

    var body: some View {
        content
            .modifier(NodeModifiers(node: node, tint: tint))
    }

    /// Rings and progress bars draw in the node's color, else the tint.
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
                .font(font(text.style, text.weight))
                .multilineTextAlignment(text.alignment?.textAlignment ?? .leading)
                .lineLimit(text.lineLimit)
        case .number(let number):
            Text(context.format(number.value, as: number.format ?? .number))
                .font(font(number.style ?? .title, number.weight ?? .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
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
            Image(systemName: symbol.name)
                .font(symbol.size.map { Font.system(size: CGFloat($0)) } ?? font(symbol.style, nil))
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

    private func children(_ stack: MiniAppNode.Stack) -> some View {
        ForEach(stack.children.indices, id: \.self) { index in
            // AnyView breaks the recursion in NodeView's opaque body type.
            AnyView(NodeView(node: stack.children[index], context: context))
        }
    }

    private func font(_ style: MiniAppTextStyle?, _ weight: MiniAppFontWeight?, design: Font.Design? = nil) -> Font? {
        guard style != nil || weight != nil || design != nil else { return nil }
        return .system(style?.textStyle ?? .body, design: design, weight: weight?.weight)
    }
}

private struct NodeModifiers: ViewModifier {
    let node: MiniAppNode
    let tint: Color

    func body(content: Content) -> some View {
        content
            .padding(node.padding.map { CGFloat($0) } ?? 0)
            .frame(maxWidth: node.expand == true ? .infinity : nil, maxHeight: node.expand == true ? .infinity : nil)
            .foregroundStyle(optional: node.color?.color(tint: tint))
    }
}

extension View {
    /// A ring's `size` is fixed on the phone; the watch screen is narrower than most rings, so there it is a maximum.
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

// MARK: - Environment and mappings

extension EnvironmentValues {
    /// The mini-app's tint, for `"color": "tint"`.
    @Entry var miniAppTint: Color = .accentColor
}

extension View {
    /// Sets the mini-app tint both as SwiftUI tint and for `"color": "tint"`.
    public func miniAppTint(_ color: Color) -> some View {
        environment(\.miniAppTint, color).tint(color)
    }

    @ViewBuilder fileprivate func foregroundStyle(optional color: Color?) -> some View {
        if let color { foregroundStyle(color) } else { self }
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
        case .center, .top, .bottom: .center
        }
    }

    var vertical: VerticalAlignment {
        switch self {
        case .top, .topLeading, .topTrailing: .top
        case .bottom, .bottomLeading, .bottomTrailing: .bottom
        case .center, .leading, .trailing: .center
        }
    }

    var alignment: Alignment {
        Alignment(horizontal: horizontal, vertical: vertical)
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading, .topLeading, .bottomLeading: .leading
        case .trailing, .topTrailing, .bottomTrailing: .trailing
        case .center, .top, .bottom: .center
        }
    }
}
#endif
