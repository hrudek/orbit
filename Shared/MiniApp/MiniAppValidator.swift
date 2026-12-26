import Foundation

public enum MiniAppValidator {
    public struct Issue: Hashable, Sendable, CustomStringConvertible {
        public var path: String
        public var message: String

        public var description: String { "\(path): \(message)" }
    }

    public static func isValidID(_ id: String) -> Bool {
        guard let first = id.unicodeScalars.first, id.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        return first != "-" && id.unicodeScalars.allSatisfy(allowed.contains)
    }

    public static func issues(in manifest: MiniAppManifest) -> [Issue] {
        var issues: [Issue] = []
        if !isValidID(manifest.id) {
            issues.append(Issue(path: "id", message: "must match ^[a-z0-9][a-z0-9-]{0,63}$"))
        }
        if manifest.name.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(Issue(path: "name", message: "must not be empty"))
        }
        if manifest.symbol.isEmpty {
            issues.append(Issue(path: "symbol", message: "must not be empty"))
        }
        if manifest.version < 1 {
            issues.append(Issue(path: "version", message: "must be 1 or more"))
        }
        for (index, key) in manifest.dataBindings.enumerated() {
            if DataCatalog.binding(for: key) == nil {
                issues.append(Issue(path: "dataBindings[\(index)]", message: "unknown data key \"\(key)\""))
            } else if manifest.dataBindings[..<index].contains(key) {
                issues.append(Issue(path: "dataBindings[\(index)]", message: "duplicate data key \"\(key)\""))
            }
        }
        let state = manifest.state ?? [:]
        checkState(state, into: &issues)
        let queries = (manifest.queries ?? [:]).mapValues(MiniAppQueries.parse)
        checkQueries(queries, into: &issues)
        var scope = Scope(declared: Set(manifest.dataBindings), state: state, inputs: [:], queries: queries)
        func fits(_ node: MiniAppNode, _ path: String) -> Bool {
            guard let issue = oversized(node, path: path) else { return true }
            issues.append(issue)
            return false
        }
        if fits(manifest.layout, "layout") {
            collectInputs(manifest.layout, path: "layout", into: &scope.allInputs, issues: &issues)
            scope.inputs = drawnInputs(manifest.layout, scope.allInputs)
            check(manifest.layout, path: "layout", scope: scope, interactive: true, into: &issues)
        }
        for field in manifest.widgets.unreadable {
            issues.append(Issue(path: "widgets.\(field)", message: unreadableMessage))
        }
        checkFill(manifest.widgets.background, path: "widgets.background", computed: false, into: &issues)
        if let name = manifest.widgets.tapToggle {
            if let kind = state[name]?.kind {
                if kind != .flag {
                    issues.append(Issue(path: "widgets.tapToggle", message: "\"\(name)\" is a \(kind.rawValue) state, not flag"))
                }
            } else {
                issues.append(Issue(path: "widgets.tapToggle", message: "\"\(name)\" is not declared in state"))
            }
        }
        if manifest.tint.isComputed { issues.append(Issue(path: "tint", message: MiniAppColor.computedOnly)) }
        for family in manifest.widgets.families where fits(manifest.widgets[family]!, "widgets.\(family.rawValue)") {
            check(manifest.widgets[family]!, path: "widgets.\(family.rawValue)", scope: scope, interactive: false, into: &issues)
        }
        if let web = manifest.web {
            checkWeb(web, into: &issues)
        } else if manifest.isWidgetOnly {
            if manifest.layout != .empty {
                issues.append(Issue(path: "web", message: "required with a layout; a widget-only manifest has neither"))
            }
            if manifest.widgets.families.isEmpty {
                issues.append(Issue(path: "widgets", message: "a widget-only manifest needs at least one widget family"))
            }
        }
        return issues
    }

    /// The same limits as the Executor app's validator and widget preview: a component tree (the layout or one widget
    /// family) with an icon, shape, segmented bar, switch or repeat nests at most 12 levels and holds at most 400 components.
    /// Trees without them could be valid before revision 2.3 at any size, so they have no limits.
    public static let treeLimits = (depth: 12, nodes: 400)

    /// A repeat's item counts once per cell it can draw (60 items for a computed count); a grid's rows and the hidden
    /// cells that fill its last row count too, and its rows add a level.
    static func oversized(_ root: MiniAppNode, path: String) -> Issue? {
        var pending = [(node: root, path: path, depth: 1, copies: 1)]
        var nodes = 0
        var limited = false
        var issue: Issue?
        while let (node, at, depth, copies) = pending.popLast() {
            switch node.content {
            case .icon, .shape, .segmentedBar, .switch, .repeat: limited = true
            default: break
            }
            var inner = copies, level = depth + 1
            if depth > treeLimits.depth {
                issue = issue ?? Issue(path: at, message: "nests deeper than \(treeLimits.depth) levels; flatten the layout")
            } else {
                nodes += copies
                if case .repeat(let repeated) = node.content {
                    let layout = repeated.maximumLayout
                    nodes += copies * layout.rows
                    inner = copies * max(1, layout.cells)
                    if layout.rows > 0 { level += 1 }
                }
                if nodes > treeLimits.nodes { issue = issue ?? Issue(path: path, message: "has more than \(treeLimits.nodes) components") }
            }
            if let issue, limited { return issue }
            pending += node.nested.map { (node: $0.node, path: "\(at).\($0.path)", depth: level, copies: inner) }
        }
        return nil
    }

    private static func plain(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    static let unreadableMessage = "unreadable value: check its type, option names and colors (#RRGGBB)"

    private static func unfit(_ types: [MiniAppExpression.ValueType], _ wanted: MiniAppExpression.ValueType, _ noun: String) -> [String] {
        if types.contains(where: { $0 == wanted || $0 == .any }) { return [] }
        if types.isEmpty { return ["must compute \(noun), but no branch has a value"] }
        return types.map { "must compute \(noun), not \($0 == .bool ? "true or false" : $0.rawValue)" }
    }

    /// `computed`: whether a solid fill may be a computed color (a stack's background and a shape's fill).
    private static func checkFill(_ fill: MiniAppFill?, path: String, computed: Bool = true, into issues: inout [Issue]) {
        switch fill {
        case .gradient(let gradient)?:
            if !MiniAppFill.gradientColors.contains(gradient.colors.count) {
                issues.append(Issue(path: "\(path).colors", message: "a gradient needs \(MiniAppFill.gradientColors.lowerBound) to \(MiniAppFill.gradientColors.upperBound) colors"))
            }
            if gradient.colors.contains(where: \.isComputed) { issues.append(Issue(path: "\(path).colors", message: MiniAppColor.computedOnly)) }
        case .color(let color)? where !computed && color.isComputed:
            issues.append(Issue(path: path, message: MiniAppColor.computedOnly))
        default:
            break
        }
    }

    static func hasDocumentTag(_ html: String) -> Bool {
        var rest = html.lowercased()[...]
        while let open = rest.firstRange(of: "<") {
            rest = rest[open.upperBound...]
            if rest.hasPrefix("!--") {
                guard let close = rest.firstRange(of: "-->") else { return false }
                rest = rest[close.upperBound...]
                continue
            }
            for name in ["html", "body"] where rest.hasPrefix(name) {
                let next = rest.dropFirst(name.count).first
                if let next, next.isWhitespace || next == "/" || next == ">" { return true }
            }
        }
        return false
    }

    private static func checkWeb(_ web: MiniAppWeb, into issues: inout [Issue]) {
        let bytes = web.html.utf8.count
        if bytes > MiniAppWeb.maxHTMLBytes {
            issues.append(Issue(path: "web.html", message: "\(bytes) UTF-8 bytes, at most \(MiniAppWeb.maxHTMLBytes)"))
        }
        if !hasDocumentTag(web.html) {
            issues.append(Issue(path: "web.html", message: "must be an HTML document with <html> or <body>"))
        }
        for (index, id) in web.actions.enumerated() {
            let path = "web.actions[\(index)]"
            if ActionCatalog.spec(id) == nil {
                issues.append(Issue(path: path, message: "unknown action \"\(id)\""))
            } else if !MiniAppWeb.allows(action: id) {
                issues.append(Issue(path: path, message: "\(id) is not available to web apps (only health, calendar and reminders actions)"))
            } else if web.actions[..<index].contains(id) {
                issues.append(Issue(path: path, message: "duplicate action \"\(id)\""))
            }
        }
    }

    public static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, name.count <= 32, CharacterSet.lowercaseLetters.contains(first), first.isASCII else { return false }
        return name.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
    }

    public enum InputKind: String, Sendable {
        case text, number, bool
    }

    struct Scope {
        var declared: Set<String>
        var state: [String: MiniAppStateSpec]
        var inputs: [String: InputKind]
        var queries: [String: Result<any QuerySource, QueryProblems>] = [:]
        var allInputs: [String: InputKind] = [:]
        /// The inputs of the children of the component being checked, by the UTF-8 bytes of their `when`: siblings with
        /// the same `when` are drawn together.
        var siblingInputs: [[UInt8]: [String: InputKind]] = [:]
        var inRepeat = false

        /// The type of a name in an expression, and what is wrong with it.
        func expressionType(_ key: String) -> (type: MiniAppExpression.ValueType, issue: String?) {
            if key == "index" { return inRepeat ? (.number, nil) : (.any, "index is only defined inside a repeat item") }
            if key.hasPrefix("state.") {
                guard let kind = stateKind(key) else { return (.any, "\"\(key)\" is not declared in state") }
                return (kind == .number ? .number : .text, nil)
            }
            if key.hasPrefix(MiniAppQueries.prefix) {
                let (kind, issue) = queryKind(key)
                return (kind.map(Self.valueType) ?? .any, issue)
            }
            guard let kind = DataCatalog.binding(for: key)?.kind else { return (.any, "unknown data key \"\(key)\"") }
            return (Self.valueType(kind), declared.contains(key) || key == DataKey.dateNow ? nil : "\"\(key)\" is missing from dataBindings")
        }

        static func valueType(_ kind: DataKey.Kind) -> MiniAppExpression.ValueType {
            switch kind {
            case .number: .number
            case .date: .date
            case .text: .text
            }
        }

        /// The kind of a `query.…` key (nil when its query's parameters are invalid) and what is wrong with it.
        func queryKind(_ key: String) -> (kind: DataKey.Kind?, issue: String?) {
            switch MiniAppQueries.kind(of: key, in: queries) {
            case .success(let kind): (kind, nil)
            case .failure(let problem): (nil, problem.message)
            }
        }

        func stateKind(_ key: String) -> DataKey.Kind? {
            let parts = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard parts.first == "state", parts.count == 2 || parts.count == 3, let spec = state[parts[1]] else { return nil }
            if parts.count == 3 { return parts[2] == "count" && spec.kind == .list ? .number : nil }
            return spec.kind == .text || spec.kind == .list ? .text : .number
        }
    }

    private static func checkQueries(_ queries: [String: Result<any QuerySource, QueryProblems>], into issues: inout [Issue]) {
        if queries.count > MiniAppQueries.maxQueries {
            issues.append(Issue(path: "queries", message: "at most \(MiniAppQueries.maxQueries) queries"))
        }
        for (name, parsed) in queries.sorted(by: { $0.key < $1.key }) {
            let path = "queries.\(name)"
            if !isValidName(name) { issues.append(Issue(path: path, message: "name must match ^[a-z][A-Za-z0-9]{0,31}$")) }
            if case .failure(let failure) = parsed {
                issues += failure.problems.map { Issue(path: $0.param.isEmpty ? path : "\(path).\($0.param)", message: $0.message) }
            }
        }
    }

    private static func checkState(_ state: [String: MiniAppStateSpec], into issues: inout [Issue]) {
        if state.count > 20 { issues.append(Issue(path: "state", message: "at most 20 values")) }
        for (name, spec) in state.sorted(by: { $0.key < $1.key }) {
            let path = "state.\(name)"
            if !isValidName(name) { issues.append(Issue(path: path, message: "name must match ^[a-z][A-Za-z0-9]{0,31}$")) }
            if spec.kind != .number, spec.min != nil || spec.max != nil {
                issues.append(Issue(path: path, message: "min and max are for number state only"))
            }
            if let min = spec.min, let max = spec.max, min > max { issues.append(Issue(path: path, message: "min must not be above max")) }
            if let initial = spec.initial {
                let fits = switch (spec.kind, initial) {
                case (.number, .number), (.text, .text), (.flag, .bool): true
                default: false
                }
                if !fits { issues.append(Issue(path: "\(path).initial", message: "does not fit kind \(spec.kind.rawValue)\(spec.kind == .list ? " (lists start empty)" : "")")) }
            }
        }
    }

    private static func inputKind(of node: MiniAppNode) -> (name: String, kind: InputKind)? {
        switch node.content {
        case .field(let field): (field.name, field.kind == .number ? .number : .text)
        case .stepper(let stepper): stepper.name.map { ($0, .number) }
        case .toggle(let toggle): toggle.name.map { ($0, .bool) }
        default: nil
        }
    }

    /// The inputs drawn whenever `root` is: not those in a switch case or under a `when` inside it.
    private static func drawnInputs(_ root: MiniAppNode, _ all: [String: InputKind]) -> [String: InputKind] {
        var drawn: [String: InputKind] = [:]
        var pending = [root]
        while let node = pending.popLast() {
            if let name = inputKind(of: node)?.name, let kind = all[name] { drawn[name] = kind }
            if case .switch = node.content { continue }
            pending += node.children.filter { $0.when == nil }
        }
        return drawn
    }

    private static func collectInputs(_ node: MiniAppNode, path: String, into inputs: inout [String: InputKind], issues: inout [Issue]) {
        if let (name, kind) = inputKind(of: node) {
            if !isValidName(name) {
                issues.append(Issue(path: "\(path).name", message: "must match ^[a-z][A-Za-z0-9]{0,31}$"))
            } else if inputs[name] != nil {
                issues.append(Issue(path: "\(path).name", message: "duplicate input name \"\(name)\""))
            } else {
                inputs[name] = kind
            }
        }
        for (relative, child) in node.nested {
            collectInputs(child, path: "\(path).\(relative)", into: &inputs, issues: &issues)
        }
    }

    private static func check(_ node: MiniAppNode, path: String, scope: Scope, interactive: Bool, into issues: inout [Issue]) {
        var scope = scope
        if let when = node.when {
            let drawn = scope.siblingInputs[Array(when.source.utf8)] ?? drawnInputs(node, scope.allInputs)
            scope.inputs.merge(drawn) { current, _ in current }
        }
        scope.siblingInputs = [:]
        if case .switch = node.content {} else {
            for child in node.children {
                guard let when = child.when else { continue }
                scope.siblingInputs[Array(when.source.utf8), default: [:]].merge(drawnInputs(child, scope.allInputs)) { current, _ in current }
            }
        }
        let declared = scope.declared
        func binding(_ key: String, _ field: String, numeric: Bool) {
            if key.hasPrefix("state.") {
                guard let kind = scope.stateKind(key) else {
                    issues.append(Issue(path: "\(path).\(field)", message: "\"\(key)\" is not declared in state"))
                    return
                }
                if numeric, kind != .number {
                    issues.append(Issue(path: "\(path).\(field)", message: "\"\(key)\" is not a number"))
                }
                return
            }
            if key.hasPrefix(MiniAppQueries.prefix) {
                let (kind, issue) = scope.queryKind(key)
                if let issue { issues.append(Issue(path: "\(path).\(field)", message: issue)) }
                if numeric, let kind, kind != .number {
                    issues.append(Issue(path: "\(path).\(field)", message: "\"\(key)\" is not a number"))
                }
                return
            }
            guard let kind = DataCatalog.binding(for: key)?.kind else {
                issues.append(Issue(path: "\(path).\(field)", message: "unknown data key \"\(key)\""))
                return
            }
            if key != DataKey.dateNow, !declared.contains(key) {
                issues.append(Issue(path: "\(path).\(field)", message: "\"\(key)\" is missing from dataBindings"))
            }
            if numeric, kind != .number {
                issues.append(Issue(path: "\(path).\(field)", message: "\"\(key)\" is not a number"))
            }
        }
        func expression(_ expression: MiniAppExpression, _ field: String, number: Bool = false) {
            if let error = expression.error {
                issues.append(Issue(path: "\(path).\(field)", message: "invalid expression: \(error.message)"))
                return
            }
            let (types, problems) = expression.check(name: scope.expressionType)
            issues += problems.map { Issue(path: "\(path).\(field)", message: $0) }
            if number {
                issues += unfit(types, .number, "a number").map { Issue(path: "\(path).\(field)", message: $0) }
            }
        }
        func operand(_ operand: MiniAppOperand, _ field: String) {
            switch operand {
            case .constant: break
            case .binding(let key): binding(key, field, numeric: true)
            case .expression(let computed): expression(computed, field, number: true)
            }
        }
        func length(_ value: Double?, _ field: String) {
            if let value, value < 0 {
                issues.append(Issue(path: "\(path).\(field)", message: "must be 0 or more"))
            }
        }
        func within(_ value: Double?, _ range: ClosedRange<Double>, _ field: String, unit: String = "") {
            if let value, !range.contains(value) {
                issues.append(Issue(path: "\(path).\(field)", message: "must be \(plain(range.lowerBound)) to \(plain(range.upperBound))\(unit)"))
            }
        }
        func template(_ text: String, _ field: String) {
            do {
                for part in try TextTemplate(text).parts {
                    switch part {
                    case .literal: break
                    case .value(let key, _): binding(key, field, numeric: false)
                    case .expression(let computed, _): expression(computed, field)
                    }
                }
            } catch TextTemplate.ParseError.invalidExpression(let message) {
                issues.append(Issue(path: "\(path).\(field)", message: "invalid template: invalid expression: \(message)"))
            } catch {
                issues.append(Issue(path: "\(path).\(field)", message: "invalid template: \(error)"))
            }
        }

        func symbolTemplate(_ symbol: MiniAppNode.Symbol) {
            guard let key = symbol.templateKey, !key.contains("{"), !key.contains("}"), !key.contains(":") else {
                issues.append(Issue(path: "\(path).name", message: "a dynamic symbol name is exactly one {key}, e.g. {weather.symbol}"))
                return
            }
            let found = DataCatalog.binding(for: key)
            if found?.isSymbolName == true {
                binding(key, "name", numeric: false)
            } else if found == nil, !key.hasPrefix("state."), !key.hasPrefix(MiniAppQueries.prefix) {
                issues.append(Issue(path: "\(path).name", message: "unknown data key \"\(key)\""))
            } else {
                let keys = DataCatalog.symbolNameKeys.prefix(3).joined(separator: ", ")
                issues.append(Issue(path: "\(path).name", message: "\"\(key)\" does not hold an SF Symbol name; use a symbol key such as \(keys)"))
            }
        }

        func iconTemplate(_ icon: MiniAppNode.Icon) {
            guard let key = icon.templateKey, !key.contains("{"), !key.contains("}"), !key.contains(":") else {
                issues.append(Issue(path: "\(path).name", message: "a dynamic icon name is exactly one {key}, e.g. {weather.icon}"))
                return
            }
            let found = DataCatalog.binding(for: key)
            if found?.isIconName == true {
                binding(key, "name", numeric: false)
            } else if found == nil, !key.hasPrefix("state."), !key.hasPrefix(MiniAppQueries.prefix) {
                issues.append(Issue(path: "\(path).name", message: "unknown data key \"\(key)\""))
            } else {
                let keys = DataCatalog.iconNameKeys.prefix(3).joined(separator: ", ")
                issues.append(Issue(path: "\(path).name", message: "\"\(key)\" does not hold an icon name\(keys.isEmpty ? "" : "; use an icon key such as \(keys)")"))
            }
        }
        func iconName(_ name: String, _ field: String) -> Bool {
            if MiniAppIcons.exists(name) { return true }
            issues.append(Issue(path: "\(path).\(field)", message: "unknown icon \"\(name)\"; see docs/icons/icons.json"))
            return false
        }

        func nonEmpty(_ text: String?, _ field: String) {
            if text?.trimmingCharacters(in: .whitespaces).isEmpty == true {
                issues.append(Issue(path: "\(path).\(field)", message: "must not be empty"))
            }
        }
        func actions(_ invocations: [MiniAppInvocation]) {
            if invocations.isEmpty || invocations.count > ActionCatalog.actionsPerComponent {
                issues.append(Issue(path: "\(path).actions", message: "needs 1 to \(ActionCatalog.actionsPerComponent) actions"))
            }
            for (index, invocation) in invocations.enumerated() {
                issues.append(contentsOf: invocationIssues(invocation, path: "\(path).actions[\(index)]", scope: scope))
            }
        }
        func target(state name: String?, input: String?, kind: StateKind) {
            switch (name, input) {
            case (let name?, nil):
                guard let spec = scope.state[name] else {
                    issues.append(Issue(path: "\(path).state", message: "\"\(name)\" is not declared in state"))
                    return
                }
                if spec.kind != kind {
                    issues.append(Issue(path: "\(path).state", message: "\"\(name)\" is a \(spec.kind.rawValue) state, not \(kind.rawValue)"))
                }
            case (nil, _?): break
            default: issues.append(Issue(path: path, message: "needs exactly one of state and name"))
            }
        }

        if node.content.isInteractive, !interactive {
            issues.append(Issue(path: "\(path).type", message: "\"\(node.content.type)\" only works in layout; widgets are read-only"))
            return
        }
        if node.content.isInteractive, scope.inRepeat {
            issues.append(Issue(path: "\(path).type", message: "\"\(node.content.type)\" cannot be inside a repeat"))
            return
        }
        if let when = node.when { expression(when, "when") }
        length(node.padding, "padding")
        for field in node.unreadable {
            issues.append(Issue(path: "\(path).\(field)", message: unreadableMessage))
        }
        for (field, value) in node.frame?.lengths ?? [] {
            within(value, MiniAppFrame.range, "frame.\(field)", unit: " points")
        }
        if let frame = node.frame {
            for (axis, minimum, maximum) in [("Width", frame.minWidth, frame.maxWidth), ("Height", frame.minHeight, frame.maxHeight)] {
                if let minimum, case .points(let maximum)? = maximum, minimum > maximum {
                    issues.append(Issue(path: "\(path).frame.min\(axis)", message: "must not be above max\(axis)"))
                }
            }
        }
        if node.fixedSize == MiniAppAxes.none {
            issues.append(Issue(path: "\(path).fixedSize", message: "must be true, horizontal or vertical"))
        }
        within(node.layoutPriority, -10...10, "layoutPriority")
        within(node.opacity, 0...1, "opacity")
        switch node.link {
        case .url(let text)?:
            if MiniAppLink.allowed(text) == nil {
                let schemes = ActionCatalog.urlSchemes.sorted().map { "\($0):" }.joined(separator: ", ")
                issues.append(Issue(path: "\(path).link", message: "must be a link of at most \(MiniAppLink.maxLength) characters starting with one of \(schemes)"))
            }
        case .computed(let computed)?:
            expression(computed, "link")
            if computed.error == nil {
                issues += unfit(computed.check(name: scope.expressionType).types, .text, "a link").map { Issue(path: "\(path).link", message: $0) }
            }
        case nil: break
        }
        if node.link != nil, interactive {
            issues.append(Issue(path: "\(path).link", message: "only works in widgets; in layout use a button with system.openURL"))
        }
        if let computed = node.completeReminder {
            if !computed.source.hasPrefix("=") {
                issues.append(Issue(path: "\(path).completeReminder", message: "must be an expression starting with ="))
            } else {
                expression(computed, "completeReminder")
                if computed.error == nil {
                    issues += unfit(computed.check(name: scope.expressionType).types, .text, "a reminder's id")
                        .map { Issue(path: "\(path).completeReminder", message: $0) }
                }
            }
            if interactive {
                issues.append(Issue(path: "\(path).completeReminder", message: "only works in widgets; in layout use a button with reminders.setCompleted"))
            } else if node.link != nil {
                issues.append(Issue(path: "\(path).completeReminder", message: "cannot be on a component with link; a tap does one of them"))
            }
        }
        for (field, computed) in node.computedColors {
            if let error = computed.error {
                issues.append(Issue(path: "\(path).\(field)", message: "invalid expression: \(error.message)"))
                continue
            }
            let (types, problems) = computed.check(name: scope.expressionType)
            issues += problems.map { Issue(path: "\(path).\(field)", message: $0) }
            issues += unfit(types, .text, "a color name or #RRGGBB").map { Issue(path: "\(path).\(field)", message: $0) }
            for text in computed.resultTexts where text.hasPrefix("=") || (try? MiniAppColor(string: text)) == nil {
                issues.append(Issue(path: "\(path).\(field)", message: "\"\(text)\" is not a color; use a name such as red or #RRGGBB"))
            }
        }
        func edgeAlignment(_ alignment: MiniAppAlignment?, _ field: String) {
            if alignment == .firstTextBaseline { issues.append(Issue(path: "\(path).\(field)", message: "firstTextBaseline only works in an hstack")) }
        }
        edgeAlignment(node.frame?.alignment, "frame.alignment")
        func fixedColors(_ colors: [MiniAppColor], _ field: String) {
            if colors.contains(where: \.isComputed) { issues.append(Issue(path: "\(path).\(field)", message: MiniAppColor.computedOnly)) }
        }
        switch node.content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack):
            if let spacing = stack.spacing, spacing < -40 {
                issues.append(Issue(path: "\(path).spacing", message: "must be -40 or more"))
            }
            length(stack.cornerRadius, "cornerRadius")
            if case .hstack = node.content {} else { edgeAlignment(stack.alignment, "alignment") }
            checkFill(stack.background, path: "\(path).background", into: &issues)
            for (index, child) in stack.children.enumerated() {
                check(child, path: "\(path).children[\(index)]", scope: scope, interactive: interactive, into: &issues)
            }
        case .button(let button):
            template(button.title, "title")
            nonEmpty(button.title, "title")
            nonEmpty(button.symbol, "symbol")
            actions(button.actions)
        case .quickLog(let quickLog):
            template(quickLog.title, "title")
            nonEmpty(quickLog.title, "title")
            if let subtitle = quickLog.subtitle { template(subtitle, "subtitle") }
            nonEmpty(quickLog.label, "label")
            nonEmpty(quickLog.symbol, "symbol")
            actions(quickLog.actions)
        case .stepper(let stepper):
            template(stepper.title, "title")
            target(state: stepper.state, input: stepper.name, kind: .number)
            if let step = stepper.step, step <= 0 { issues.append(Issue(path: "\(path).step", message: "must be more than 0")) }
            if let min = stepper.min, let max = stepper.max, min > max {
                issues.append(Issue(path: "\(path).min", message: "must not be above max"))
            }
        case .toggle(let toggle):
            template(toggle.title, "title")
            target(state: toggle.state, input: toggle.name, kind: .flag)
        case .field:
            break
        case .form(let form):
            length(form.spacing, "spacing")
            nonEmpty(form.submitTitle, "submitTitle")
            nonEmpty(form.symbol, "symbol")
            for (index, child) in form.children.enumerated() {
                check(child, path: "\(path).children[\(index)]", scope: scope, interactive: interactive, into: &issues)
            }
            actions(form.actions)
        case .text(let text):
            template(text.text, "text")
            if let lineLimit = text.lineLimit, lineLimit < 1 {
                issues.append(Issue(path: "\(path).lineLimit", message: "must be 1 or more"))
            }
            within(text.size, MiniAppNode.Text.sizeRange, "size", unit: " points")
            within(text.minScale, MiniAppNode.Text.minScaleRange, "minScale")
            within(text.tracking, MiniAppNode.Text.trackingRange, "tracking", unit: " points")
            edgeAlignment(text.alignment, "alignment")
        case .number(let number):
            operand(number.value, "value")
            within(number.size, MiniAppNode.Text.sizeRange, "size", unit: " points")
            within(number.minScale, MiniAppNode.Text.minScaleRange, "minScale")
            within(number.tracking, MiniAppNode.Text.trackingRange, "tracking", unit: " points")
        case .ring(let meter), .progress(let meter):
            operand(meter.value, "value")
            operand(meter.goal, "goal")
            length(meter.lineWidth, "lineWidth")
            length(meter.size, "size")
        case .gauge(let gauge):
            operand(gauge.value, "value")
            operand(gauge.goal, "goal")
            if let text = gauge.text { template(text, "text") }
            if gauge.symbol?.isEmpty == true { issues.append(Issue(path: "\(path).symbol", message: "must not be empty")) }
        case .symbol(let symbol):
            fixedColors(symbol.colors ?? [], "colors")
            if symbol.name.isEmpty { issues.append(Issue(path: "\(path).name", message: "must not be empty")) }
            if symbol.isTemplate { symbolTemplate(symbol) }
            if let fallback = symbol.fallback, fallback.isEmpty || fallback.contains("{") || fallback.contains("}") {
                issues.append(Issue(path: "\(path).fallback", message: "must be a fixed SF Symbol name"))
            }
            if symbol.renderingMode == .palette, symbol.colors?.isEmpty ?? true {
                issues.append(Issue(path: path, message: "renderingMode palette needs colors (1 to 3)"))
            }
            if let colors = symbol.colors, colors.count > 3 {
                issues.append(Issue(path: "\(path).colors", message: "at most 3 colors"))
            }
            length(symbol.size, "size")
        case .icon(let icon):
            for role in (icon.colors ?? [:]).keys.sorted() { fixedColors([icon.colors![role]!], "colors.\(role)") }
            if icon.name.isEmpty {
                issues.append(Issue(path: "\(path).name", message: "must not be empty"))
            } else if icon.isTemplate {
                iconTemplate(icon)
            } else {
                _ = iconName(icon.name, "name")
            }
            if let fallback = icon.fallback {
                if fallback.isEmpty || fallback.contains("{") || fallback.contains("}") {
                    issues.append(Issue(path: "\(path).fallback", message: "must be a fixed icon name"))
                } else {
                    _ = iconName(fallback, "fallback")
                }
            }
            for role in (icon.colors ?? [:]).keys.sorted() where !MiniAppIcons.roles.contains(role) {
                issues.append(Issue(path: "\(path).colors.\(role)", message: "unknown layer role; use \(MiniAppIcons.roles.joined(separator: ", "))"))
            }
            within(icon.size, MiniAppNode.Icon.sizeRange, "size", unit: " points")
        case .shape(let shape):
            checkFill(shape.fill, path: "\(path).fill", into: &issues)
            length(shape.lineWidth, "lineWidth")
            length(shape.cornerRadius, "cornerRadius")
        case .segmentedBar(let bar):
            let count = MiniAppNode.SegmentedBar.segmentCount
            if !count.contains(bar.segments.count) {
                issues.append(Issue(path: "\(path).segments", message: "needs \(count.lowerBound) to \(count.upperBound) segments"))
            }
            for (index, segment) in bar.segments.enumerated() {
                operand(segment.value, "segments[\(index)].value")
                if let label = segment.label { template(label, "segments[\(index)].label") }
                if segment.label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                    issues.append(Issue(path: "\(path).segments[\(index)].label", message: "must not be empty"))
                }
            }
            within(bar.height, MiniAppNode.SegmentedBar.heightRange, "height", unit: " points")
            length(bar.spacing, "spacing")
            length(bar.cornerRadius, "cornerRadius")
            length(bar.minLength, "minLength")
        case .switch(let choice):
            if let computed = choice.expression {
                expression(computed, "value")
            } else if choice.value.contains("{") || choice.value.contains("}") {
                issues.append(Issue(path: "\(path).value", message: "a data key or state.<name> without braces, e.g. weather.condition"))
            } else {
                binding(choice.value, "value", numeric: false)
            }
            if choice.cases.isEmpty {
                issues.append(Issue(path: "\(path).cases", message: "needs at least one case"))
            }
            for (relative, child) in node.nested {
                var inner = scope
                inner.inputs.merge(drawnInputs(child, scope.allInputs)) { current, _ in current }
                check(child, path: "\(path).\(relative)", scope: inner, interactive: interactive, into: &issues)
            }
        case .repeat(let repeated):
            switch repeated.count {
            case .constant(let count):
                if !(1...Double(MiniAppNode.Repeat.countRange.upperBound)).contains(count) || count.rounded() != count {
                    issues.append(Issue(path: "\(path).count", message: "must be a whole number from 1 to 60, or an expression"))
                }
            case .expression:
                operand(repeated.count, "count")
            default:
                issues.append(Issue(path: "\(path).count", message: "must be a whole number from 1 to 60, or an expression"))
            }
            if let columns = repeated.columns, !MiniAppNode.Repeat.countRange.contains(columns) {
                issues.append(Issue(path: "\(path).columns", message: "must be 1 to 60"))
            }
            for (field, spacing) in [("spacing", repeated.spacing), ("rowSpacing", repeated.rowSpacing)] {
                if let spacing, spacing < -40 { issues.append(Issue(path: "\(path).\(field)", message: "must be -40 or more")) }
            }
            edgeAlignment(repeated.alignment, "alignment")
            var inner = scope
            inner.inRepeat = true
            check(repeated.item, path: "\(path).item", scope: inner, interactive: interactive, into: &issues)
        case .spacer(let spacer):
            length(spacer.minLength, "minLength")
        case .divider:
            break
        case .unknown(let type):
            issues.append(Issue(path: "\(path).type", message: "unknown component type \"\(type)\""))
        case .invalid(let type, let reason):
            issues.append(Issue(path: path, message: "invalid component \"\(type)\": \(reason)"))
        }
    }

    static func invocationIssues(_ invocation: MiniAppInvocation, path: String, scope: Scope) -> [Issue] {
        guard let spec = ActionCatalog.spec(invocation.action) else {
            if let unsupported = ActionCatalog.unsupported.first(where: { $0.id == invocation.action }) {
                return [Issue(path: "\(path).action", message: "\"\(invocation.action)\" is not possible on iOS: \(unsupported.reason)")]
            }
            return [Issue(path: "\(path).action", message: "unknown action \"\(invocation.action)\"")]
        }
        var issues: [Issue] = []
        for name in invocation.params.keys.sorted() where spec.param(name) == nil {
            let known = spec.params.map(\.name)
            issues.append(Issue(path: "\(path).params.\(name)",
                                message: "\(spec.id) has no parameter \"\(name)\"\(known.isEmpty ? "" : "; use \(known.joined(separator: ", "))")"))
        }
        for param in spec.params {
            let field = "\(path).params.\(param.name)"
            switch invocation.params[param.name] {
            case nil:
                if param.required { issues.append(Issue(path: field, message: "missing required parameter")) }
            case .literal(let value):
                if case .failure(let failure) = ActionResolver.check(value, param, state: scope.state) {
                    issues.append(Issue(path: field, message: failure.message))
                } else if param.type == .number, case .text = value {
                    issues.append(Issue(path: field, message: "must be a number, not text"))
                } else if param.type == .text, case .number = value {
                    issues.append(Issue(path: field, message: "must be text, not a number"))
                }
            case .input(let name):
                guard let kind = scope.inputs[name] else {
                    issues.append(Issue(path: field, message: scope.allInputs[name] == nil
                        ? "no field, stepper or toggle named \"\(name)\""
                        : "input \"\(name)\" can be hidden while this shows (it is in a switch case or a component with when); read it only inside that case or component"))
                    continue
                }
                let fits = switch param.type {
                case .number: kind == .number
                case .text: kind == .text || kind == .number
                case .bool: kind == .bool
                case .choice, .state: false
                }
                if !fits {
                    issues.append(Issue(path: field, message: param.type == .choice || param.type == .state
                        ? "must be a literal" : "input \"\(name)\" holds \(kind.rawValue), not \(param.type.rawValue)"))
                }
            case .data(let key):
                let kind: DataKey.Kind?
                if key.hasPrefix("state.") {
                    kind = scope.stateKind(key)
                    if kind == nil { issues.append(Issue(path: field, message: "\"\(key)\" is not declared in state")) }
                } else if key.hasPrefix(MiniAppQueries.prefix) {
                    let (found, issue) = scope.queryKind(key)
                    if let issue { issues.append(Issue(path: field, message: issue)) }
                    kind = found
                } else {
                    kind = DataCatalog.binding(for: key)?.kind
                    if kind == nil {
                        issues.append(Issue(path: field, message: "unknown data key \"\(key)\""))
                    } else if !scope.declared.contains(key), key != DataKey.dateNow {
                        issues.append(Issue(path: field, message: "\"\(key)\" is missing from dataBindings"))
                    }
                }
                guard let kind else { continue }
                let fits = switch param.type {
                case .number: kind == .number
                case .text: kind == .text || kind == .number
                case .bool, .choice, .state: false
                }
                if !fits { issues.append(Issue(path: field, message: "\"\(key)\" holds \(kind.rawValue), which \(param.name) (\(param.type.rawValue)) cannot take")) }
            }
        }
        return issues
    }
}
