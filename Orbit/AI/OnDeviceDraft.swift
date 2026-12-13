import Foundation

/// Turns the on-device model's simplified draft (`OnDeviceDraftSchema`) into a manifest: the blocks
/// stacked in the app, the first value as the widget. Unknown kinds and keys are dropped; the
/// validator reports whatever is still wrong.
enum OnDeviceDraft {
    static let colors = ["blue", "green", "orange", "red", "purple", "pink", "teal", "indigo", "yellow", "mint"]

    static func manifest(from draft: JSONValue, bindings: [String: CompactBinding]) -> JSONValue {
        let name = draft["name"]?.string.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let blocks = blocks(in: draft, bindings: bindings)
        let keys = keys(of: blocks, after: [])
        let primary = blocks.first { $0.key != nil } ?? blocks.first
        var widgets: [String: JSONValue] = [:]
        if let primary {
            widgets["systemSmall"] = ["type": "vstack", "alignment": "leading", "spacing": 6, "children": [
                ["type": "text", "text": .string(name), "style": "headline", "lineLimit": 1],
                primary.component(compact: true),
            ]]
            if primary.key != nil {
                widgets["accessoryRectangular"] = ["type": "vstack", "alignment": "leading", "children": [
                    ["type": "text", "text": .string(name), "style": "headline", "lineLimit": 1],
                    ["type": "text", "text": .string(primary.placeholder), "lineLimit": 1],
                ]]
            }
        }
        var manifest: [String: JSONValue] = [
            "formatVersion": 1,
            "id": .string(id(for: name)),
            "name": .string(name),
            "symbol": .string(draft["symbol"]?.string ?? "square.grid.2x2"),
            "tint": .string(draft["tint"]?.string.flatMap { colors.contains($0) ? $0 : nil } ?? "blue"),
            "version": 1,
            "dataBindings": .array(keys.map(JSONValue.string)),
            "layout": ["type": "vstack", "alignment": "leading", "spacing": 16, "padding": 16,
                       "children": .array(blocks.map { $0.component(compact: false) })],
            "widgets": .object(widgets),
        ]
        if let summary = draft["summary"]?.string, !summary.isEmpty { manifest["summary"] = .string(summary) }
        return .object(manifest)
    }

    /// An edit: the draft's name, symbol, tint and summary, and its blocks for data or text the
    /// manifest does not show yet, appended to the layout. Widgets and existing parts stay.
    static func apply(_ draft: JSONValue, to original: JSONValue, bindings: [String: CompactBinding]) -> JSONValue {
        guard case .object(var manifest) = original else { return original }
        for field in ["name", "symbol", "summary"] {
            if let value = draft[field]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                manifest[field] = .string(value)
            }
        }
        if let tint = draft["tint"]?.string, colors.contains(tint) { manifest["tint"] = .string(tint) }
        let existing = manifest["dataBindings"]?.array?.compactMap(\.string) ?? []
        let shownText = (try? original.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let added = blocks(in: draft, bindings: bindings).filter { block in
            if let key = block.key { return !existing.contains(key) }
            return block.kind == "text" && !block.text.isEmpty && !shownText.contains(block.text)
        }
        guard !added.isEmpty else { return .object(manifest) }
        let parts = added.map { $0.component(compact: false) }
        if case .object(var layout)? = manifest["layout"], layout["type"] == "vstack", let children = layout["children"]?.array {
            layout["children"] = .array(children + parts)
            manifest["layout"] = .object(layout)
        } else {
            manifest["layout"] = ["type": "vstack", "alignment": "leading", "spacing": 16,
                                  "children": .array([manifest["layout"] ?? .null] + parts)]
        }
        manifest["dataBindings"] = .array(keys(of: added, after: existing).map(JSONValue.string))
        return .object(manifest)
    }

    static func blocks(in draft: JSONValue, bindings: [String: CompactBinding]) -> [Block] {
        (draft["blocks"]?.array ?? []).prefix(OnDeviceDraftSchema.maxBlocks).compactMap { block -> Block? in
            guard let kind = block["kind"]?.string, OnDeviceDraftSchema.blockKinds.contains(kind) else { return nil }
            return Block(kind: kind, text: block["text"]?.string ?? "", binding: block["key"]?.string.flatMap { bindings[$0] })
        }
    }

    /// `existing`, then the keys the blocks read, each once.
    static func keys(of blocks: [Block], after existing: [String]) -> [String] {
        var keys = existing
        for key in blocks.compactMap(\.key) + blocks.compactMap(\.goalKey) where !keys.contains(key) { keys.append(key) }
        return keys
    }

    /// A valid id from the name: "Schritte heute" → "schritte-heute".
    static func id(for name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .replacingOccurrences(of: "ß", with: "ss")
        let parts = folded.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let id = String(parts.joined(separator: "-").prefix(64)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return id.isEmpty ? "mini-app" : id
    }

    struct Block {
        var kind: String
        var text: String
        var binding: CompactBinding?

        var key: String? { binding?.key }

        /// Rings and bars run to the key's goal (`….goal` or `…Goal`); a fraction such as `….progress` runs to 1.
        var goalKey: String? {
            guard kind == "ring" || kind == "progress", let key, binding?.kind == .number else { return nil }
            let prefix = key.split(separator: ".").dropLast().joined(separator: ".")
            return [prefix + ".goal", key + "Goal"].first { $0 != key && DataCatalog.binding(for: $0)?.kind == .number }
        }

        private var goal: JSONValue? {
            if let goalKey { return .string(goalKey) }
            return binding?.display == .percent ? 1 : nil
        }

        /// The value as text: `{key:unit}` for numbers with a unit, `{key:date}` for dates.
        var placeholder: String {
            guard let binding else { return "" }
            switch binding.kind {
            case .number: return binding.display == nil ? "{\(binding.key)}" : "{\(binding.key):unit}"
            case .date: return "{\(binding.key):date}"
            case .text: return "{\(binding.key)}"
            }
        }

        func component(compact: Bool) -> JSONValue {
            let label: JSONValue = ["type": "text", "text": .string(text), "style": compact ? "caption" : "subheadline",
                                    "color": "secondary"]
            switch kind {
            case "title":
                return ["type": "text", "text": .string(text), "style": "title", "weight": "bold"]
            case "ring", "progress":
                guard let key, let goal else { return Block(kind: "value", text: text, binding: binding).component(compact: compact) }
                let bar: JSONValue = kind == "ring"
                    ? ["type": "ring", "value": .string(key), "goal": goal, "lineWidth": compact ? 8 : 12, "size": compact ? 56 : 96]
                    : ["type": "progress", "value": .string(key), "goal": goal]
                return ["type": kind == "ring" ? "hstack" : "vstack", "alignment": kind == "ring" ? "center" : "leading",
                        "spacing": 8, "children": [bar, label]]
            case "value":
                guard let binding else { return ["type": "text", "text": .string(text), "style": "body"] }
                let value: JSONValue
                if binding.kind == .number {
                    var number: [String: JSONValue] = ["type": "number", "value": .string(binding.key), "style": compact ? "title2" : "largeTitle"]
                    if binding.display != nil { number["format"] = "unit" }
                    value = .object(number)
                } else {
                    value = ["type": "text", "text": .string(placeholder), "style": compact ? "title3" : "title"]
                }
                return ["type": "vstack", "alignment": "leading", "spacing": 2, "children": [label, value]]
            default:
                return ["type": "text", "text": .string(text), "style": "body"]
            }
        }
    }
}
