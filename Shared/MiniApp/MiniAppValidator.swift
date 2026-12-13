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
        let declared = Set(manifest.dataBindings)
        var trees = [("layout", manifest.layout)]
        for family in manifest.widgets.families {
            trees.append(("widgets.\(family.rawValue)", manifest.widgets[family]!))
        }
        for (path, node) in trees {
            check(node, path: path, declared: declared, into: &issues)
        }
        return issues
    }

    private static func check(_ node: MiniAppNode, path: String, declared: Set<String>, into issues: inout [Issue]) {
        func binding(_ key: String, _ field: String, numeric: Bool) {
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

        length(node.padding, "padding")
        switch node.content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack):
            length(stack.spacing, "spacing")
            for (index, child) in stack.children.enumerated() {
                check(child, path: "\(path).children[\(index)]", declared: declared, into: &issues)
            }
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
}
