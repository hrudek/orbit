import Foundation

/// Checks what the decoder cannot: ids, bindings and templates. Decoding is lenient so a slightly
/// off manifest still renders; validation is strict so a generator can be told what to fix.
public enum MiniAppValidator {
    public struct Issue: Hashable, Sendable, CustomStringConvertible {
        public var path: String
        public var message: String

        public var description: String { "\(path): \(message)" }
    }

    /// Lowercase letters, digits and dashes; it names the manifest's file.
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
        var scope = Scope(declared: Set(manifest.dataBindings), state: state, inputs: [:])
        collectInputs(manifest.layout, path: "layout", into: &scope.inputs, issues: &issues)
        check(manifest.layout, path: "layout", scope: scope, interactive: true, into: &issues)
        for family in manifest.widgets.families {
            check(manifest.widgets[family]!, path: "widgets.\(family.rawValue)", scope: scope, interactive: false, into: &issues)
        }
        if let web = manifest.web {
            checkWeb(web, into: &issues)
        }
        return issues
    }

    /// The page must be one self-contained document: Orbit loads nothing else and blocks the network.
    private static func checkWeb(_ web: MiniAppWeb, into issues: inout [Issue]) {
        let bytes = web.html.utf8.count
        if bytes > MiniAppWeb.maxHTMLBytes {
            issues.append(Issue(path: "web.html", message: "\(bytes) UTF-8 bytes, at most \(MiniAppWeb.maxHTMLBytes)"))
        }
        let lowered = web.html.lowercased()
        if !lowered.contains("<html") && !lowered.contains("<body") {
            issues.append(Issue(path: "web.html", message: "must be an HTML document with <html> or <body>"))
        }
        for tag in externalResources(in: web.html) {
            issues.append(Issue(path: "web.html", message: "\(tag) is not allowed: put scripts and styles inline, and no <base>, <iframe>, <object> or <embed>"))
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

    /// Tags that load or point at something outside the page: `<script src>`, `<link href>`, and any `<base>`,
    /// `<iframe>`, `<object>` or `<embed>`. Scans every `<` of the document, comments and script text included,
    /// so it may reject more than a browser would load; attributes are read the way HTML's tokenizer reads them.
    static func externalResources(in html: String) -> [String] {
        let bytes = Array(html.utf8).map { (0x41...0x5A).contains($0) ? $0 | 0x20 : $0 }
        var found: [String] = []
        for start in bytes.indices where bytes[start] == UInt8(ascii: "<") {
            for name in ["script", "link", "base", "iframe", "object", "embed"] {
                let end = start + 1 + name.utf8.count
                guard bytes[(start + 1)...].starts(with: name.utf8),
                      end == bytes.count || isHTMLSpace(bytes[end]) || bytes[end] == UInt8(ascii: "/") || bytes[end] == UInt8(ascii: ">")
                else { continue }
                switch name {
                case "script": if attributeNames(bytes, from: end).contains("src") { found.append("<script src>") }
                case "link": if attributeNames(bytes, from: end).contains("href") { found.append("<link href>") }
                default: found.append("<\(name)>")
                }
            }
        }
        return found
    }

    private static func isHTMLSpace(_ byte: UInt8) -> Bool {
        [0x09, 0x0A, 0x0C, 0x0D, 0x20].contains(byte)
    }

    /// The attribute names of a start tag whose name ends at `index`, following HTML's tokenizer states.
    private static func attributeNames(_ bytes: [UInt8], from index: Int) -> [String] {
        enum State { case beforeName, name, afterName, beforeValue, quoted(UInt8), unquoted }
        var state = State.beforeName
        var names: [String] = []
        var name: [UInt8] = []
        var index = index
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            switch state {
            // After a quoted value and after `/` the tokenizer goes on as before a name.
            case .beforeName:
                if byte == UInt8(ascii: ">") { return names }
                if !isHTMLSpace(byte), byte != UInt8(ascii: "/") { name = [byte]; state = .name }
            case .name:
                if byte == UInt8(ascii: ">") { names.append(String(decoding: name, as: UTF8.self)); return names }
                if isHTMLSpace(byte) || byte == UInt8(ascii: "/") || byte == UInt8(ascii: "=") {
                    names.append(String(decoding: name, as: UTF8.self))
                    state = byte == UInt8(ascii: "=") ? .beforeValue : byte == UInt8(ascii: "/") ? .beforeName : .afterName
                } else {
                    name.append(byte)
                }
            case .afterName:
                if byte == UInt8(ascii: ">") { return names }
                if byte == UInt8(ascii: "=") { state = .beforeValue }
                else if byte == UInt8(ascii: "/") { state = .beforeName }
                else if !isHTMLSpace(byte) { name = [byte]; state = .name }
            case .beforeValue:
                if byte == UInt8(ascii: ">") { return names }
                if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") { state = .quoted(byte) }
                else if !isHTMLSpace(byte) { state = .unquoted }
            case .quoted(let quote):
                if byte == quote { state = .beforeName }
            case .unquoted:
                if byte == UInt8(ascii: ">") { return names }
                if isHTMLSpace(byte) { state = .beforeName }
            }
        }
        return names
    }

    /// Input names and state names: `^[a-z][A-Za-z0-9]{0,31}$`.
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

        /// The kind of a `state.<name>` or `state.<name>.count` key, nil when it is not declared.
        func stateKind(_ key: String) -> DataKey.Kind? {
            let parts = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard parts.first == "state", parts.count == 2 || parts.count == 3, let spec = state[parts[1]] else { return nil }
            if parts.count == 3 { return parts[2] == "count" && spec.kind == .list ? .number : nil }
            return spec.kind == .text || spec.kind == .list ? .text : .number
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

    private static func collectInputs(_ node: MiniAppNode, path: String, into inputs: inout [String: InputKind], issues: inout [Issue]) {
        func add(_ name: String?, _ kind: InputKind) {
            guard let name else { return }
            if !isValidName(name) {
                issues.append(Issue(path: "\(path).name", message: "must match ^[a-z][A-Za-z0-9]{0,31}$"))
            } else if inputs[name] != nil {
                issues.append(Issue(path: "\(path).name", message: "duplicate input name \"\(name)\""))
            } else {
                inputs[name] = kind
            }
        }
        switch node.content {
        case .field(let field): add(field.name, field.kind == .number ? .number : .text)
        case .stepper(let stepper): add(stepper.name, .number)
        case .toggle(let toggle): add(toggle.name, .bool)
        default: break
        }
        for (index, child) in node.children.enumerated() {
            collectInputs(child, path: "\(path).children[\(index)]", into: &inputs, issues: &issues)
        }
    }

    private static func check(_ node: MiniAppNode, path: String, scope: Scope, interactive: Bool, into issues: inout [Issue]) {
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
        func operand(_ operand: MiniAppOperand, _ field: String) {
            if case .binding(let key) = operand { binding(key, field, numeric: true) }
        }
        func length(_ value: Double?, _ field: String) {
            if let value, value < 0 {
                issues.append(Issue(path: "\(path).\(field)", message: "must be 0 or more"))
            }
        }
        func template(_ text: String, _ field: String) {
            do {
                for key in try TextTemplate(text).keys { binding(key, field, numeric: false) }
            } catch {
                issues.append(Issue(path: "\(path).\(field)", message: "invalid template: \(error)"))
            }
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
        length(node.padding, "padding")
        switch node.content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack):
            length(stack.spacing, "spacing")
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
        case .number(let number):
            operand(number.value, "value")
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
            if symbol.name.isEmpty { issues.append(Issue(path: "\(path).name", message: "must not be empty")) }
            length(symbol.size, "size")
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

    /// Unknown or unsupported actions, unknown and missing parameters, type mismatches and ranges.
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
                    issues.append(Issue(path: field, message: "no field, stepper or toggle named \"\(name)\""))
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
