#if canImport(SwiftUI)
import Observation
import SwiftUI

/// How interactive components reach the app. Only the app's mini-app screen sets it; widgets, the watch
/// and previews draw the components disabled.
public struct MiniAppActionHandler: Sendable {
    /// Runs the actions with the current inputs; true when all succeeded.
    public var run: @MainActor @Sendable (_ actions: [MiniAppInvocation], _ inputs: [String: ActionValue]) async -> Bool
    /// A stepper or toggle bound to `state` changed it.
    public var setState: @MainActor @Sendable (_ name: String, _ value: StateValue) -> Void

    public init(run: @escaping @MainActor @Sendable ([MiniAppInvocation], [String: ActionValue]) async -> Bool,
                setState: @escaping @MainActor @Sendable (String, StateValue) -> Void) {
        self.run = run
        self.setState = setState
    }
}

/// The values of a layout's fields, steppers and toggles that have a `name`.
@MainActor
@Observable
public final class MiniAppInputs {
    public var values: [String: ActionValue] = [:]

    public init() {}
}

extension EnvironmentValues {
    @Entry public var miniAppActions: MiniAppActionHandler? = nil
}

struct ActionButtonView: View {
    let title: String
    let symbol: String?
    let style: MiniAppButtonStyle
    let actions: [MiniAppInvocation]
    /// Inputs cleared after the actions succeed (a form's fields).
    var clears: [String] = []
    @Environment(\.miniAppActions) private var handler
    @Environment(MiniAppInputs.self) private var inputs
    @State private var running = false

    private var destructive: Bool {
        actions.contains { ActionCatalog.spec($0.action)?.destructive == true }
    }

    var body: some View {
        styled(Button(role: destructive ? .destructive : nil, action: run) {
            if running {
                ProgressView()
            } else if let symbol {
                Label(title, systemImage: symbol)
            } else {
                Text(title)
            }
        })
        .disabled(handler == nil || running)
    }

    @ViewBuilder private func styled(_ button: some View) -> some View {
        switch style {
        case .prominent: button.buttonStyle(.borderedProminent)
        case .bordered: button.buttonStyle(.bordered)
        case .plain: button.buttonStyle(.borderless)
        }
    }

    private func run() {
        guard let handler, !running else { return }
        running = true
        let values = inputs.values
        Task {
            if await handler.run(actions, values) {
                for name in clears { inputs.values[name] = nil }
            }
            running = false
        }
    }
}

struct QuickLogView: View {
    let quickLog: MiniAppNode.QuickLog
    let context: DataContext
    @Environment(\.miniAppTint) private var tint

    var body: some View {
        HStack(spacing: 12) {
            if let symbol = quickLog.symbol {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(tint)
                    .frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(TextTemplate.render(quickLog.title, in: context))
                    .font(.headline)
                if let subtitle = quickLog.subtitle {
                    Text(TextTemplate.render(subtitle, in: context))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            ActionButtonView(title: quickLog.label, symbol: nil, style: .prominent, actions: quickLog.actions)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
    }
}

struct StepperNodeView: View {
    let stepper: MiniAppNode.Stepper
    let context: DataContext
    @Environment(\.miniAppActions) private var handler
    @Environment(MiniAppInputs.self) private var inputs

    private var range: ClosedRange<Double> {
        let low = stepper.min ?? (stepper.state == nil ? 0 : -1_000_000)
        return low...max(low, stepper.max ?? 1_000_000)
    }

    private var value: Double {
        if let state = stepper.state { return context.number(.binding("state.\(state)")) ?? 0 }
        return stepper.name.flatMap { inputs.values[$0]?.number } ?? max(range.lowerBound, 0)
    }

    var body: some View {
        let binding = Binding<Double> {
            value
        } set: { new in
            if let state = stepper.state {
                handler?.setState(state, .number(new))
            } else if let name = stepper.name {
                inputs.values[name] = .number(new)
            }
        }
        Stepper(value: binding, in: range, step: stepper.step ?? 1) {
            Text(TextTemplate.render(stepper.title, in: context))
                .contentTransition(.numericText())
        }
        .disabled(handler == nil)
        .task {
            // A named stepper starts at its lower bound, so an action reads what it shows.
            if let name = stepper.name, inputs.values[name] == nil { inputs.values[name] = .number(value) }
        }
    }
}

struct ToggleNodeView: View {
    let toggle: MiniAppNode.Toggle
    let context: DataContext
    @Environment(\.miniAppActions) private var handler
    @Environment(MiniAppInputs.self) private var inputs

    var body: some View {
        let binding = Binding<Bool> {
            if let state = toggle.state { return context.number(.binding("state.\(state)")) == 1 }
            return toggle.name.flatMap { inputs.values[$0]?.bool } ?? false
        } set: { new in
            if let state = toggle.state {
                handler?.setState(state, .flag(new))
            } else if let name = toggle.name {
                inputs.values[name] = .bool(new)
            }
        }
        Toggle(TextTemplate.render(toggle.title, in: context), isOn: binding)
            .disabled(handler == nil)
    }
}

struct FieldNodeView: View {
    let field: MiniAppNode.Field
    @Environment(\.miniAppActions) private var handler
    @Environment(MiniAppInputs.self) private var inputs

    var body: some View {
        let text = Binding<String> {
            inputs.values[field.name]?.text ?? ""
        } set: { new in
            inputs.values[field.name] = new.isEmpty ? nil : .text(new)
        }
        VStack(alignment: .leading, spacing: 4) {
            if let label = field.label {
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            TextField(field.label ?? field.name, text: text, prompt: field.placeholder.map { Text($0) })
                #if os(iOS)
                .textFieldStyle(.roundedBorder)
                .keyboardType(field.kind == .number ? .decimalPad : .default)
                #endif
        }
        .disabled(handler == nil)
    }
}

extension MiniAppNode {
    /// Names of the inputs in this subtree, for a form to clear.
    var inputNames: [String] {
        allNodes.compactMap { node in
            switch node.content {
            case .field(let field): field.name
            case .stepper(let stepper): stepper.name
            case .toggle(let toggle): toggle.name
            default: nil
            }
        }
    }
}
#endif
