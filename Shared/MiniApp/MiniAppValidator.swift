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
        if manifest.version < 1 {
            issues.append(Issue(path: "version", message: "must be 1 or more"))
        }
        for (index, key) in manifest.dataBindings.enumerated() where DataKey.catalog[key] == nil {
            issues.append(Issue(path: "dataBindings[\(index)]", message: "unknown data key \"\(key)\""))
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
            if key == DataKey.dateNow { return }
            guard let kind = DataKey.catalog[key] else {
                issues.append(Issue(path: "\(path).\(field)", message: "unknown data key \"\(key)\""))
                return
            }
            if !declared.contains(key) {
                issues.append(Issue(path: "\(path).\(field)", message: "\"\(key)\" is missing from dataBindings"))
            }
            if numeric, kind != .number {
                issues.append(Issue(path: "\(path).\(field)", message: "\"\(key)\" is not a number"))
            }
        }
        func operand(_ operand: MiniAppOperand, _ field: String) {
            if case .binding(let key) = operand { binding(key, field, numeric: true) }
        }
        func template(_ text: String, _ field: String) {
            do {
                for key in try TextTemplate(text).keys { binding(key, field, numeric: false) }
            } catch {
                issues.append(Issue(path: "\(path).\(field)", message: "invalid template: \(error)"))
            }
        }

        switch node.content {
        case .vstack(let stack), .hstack(let stack), .zstack(let stack):
            for (index, child) in stack.children.enumerated() {
                check(child, path: "\(path).children[\(index)]", declared: declared, into: &issues)
            }
        case .text(let text):
            template(text.text, "text")
        case .number(let number):
            if case .binding(let key) = number.value { binding(key, "value", numeric: false) }
        case .ring(let meter), .progress(let meter):
            operand(meter.value, "value")
            operand(meter.goal, "goal")
        case .gauge(let gauge):
            operand(gauge.value, "value")
            operand(gauge.goal, "goal")
            if let text = gauge.text { template(text, "text") }
        case .symbol(let symbol):
            if symbol.name.isEmpty { issues.append(Issue(path: "\(path).name", message: "must not be empty")) }
        case .spacer, .divider:
            break
        case .unknown(let type):
            issues.append(Issue(path: "\(path).type", message: "unknown component type \"\(type)\""))
        }
    }
}
