import Foundation

struct ManifestImportError: Error, Equatable, LocalizedError {
    var path: String?
    var reason: String
    var needsExecutor = false

    var errorDescription: String? {
        path.map { "\($0): \(reason)" } ?? reason
    }

    static let executorReason = "This needs an Executor deployment."
}

enum ManifestImport {
    static let maxBytes = 1 << 20

    static func read(_ file: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        return try handle.read(upToCount: maxBytes + 1) ?? Data()
    }

    static func manifest(from data: Data) throws(ManifestImportError) -> MiniAppManifest {
        guard data.count <= maxBytes else { throw ManifestImportError(reason: "The file is larger than 1 MB.") }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ManifestImportError(reason: "This is not a text file. Choose the JSON file, not an archive.")
        }
        let raw = try object(in: text)
        try checkFields(raw)
        let manifest: MiniAppManifest
        do {
            manifest = try MiniAppManifest.decode(raw.encoded())
        } catch {
            throw decodingFailure(error)
        }
        try checkNothingDropped(raw, manifest)
        if let issue = MiniAppValidator.issues(in: manifest).first {
            throw ManifestImportError(path: issue.path, reason: issue.message)
        }
        return manifest
    }

    private static func object(in text: String) throws(ManifestImportError) -> JSONValue {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard !text.isEmpty else { throw ManifestImportError(reason: "There is no JSON to read.") }
        guard let value = try? JSONValue.decode(Data(unfenced(text).utf8)) else {
            throw ManifestImportError(reason: text.first == "{" || text.hasPrefix("```")
                ? "The JSON is incomplete or has more than one object." : "Paste only the JSON object, without other text.")
        }
        guard value.object != nil else { throw ManifestImportError(reason: "The JSON must be one object.") }
        return value
    }

    private static func unfenced(_ text: String) -> String {
        guard text.hasPrefix("```"), text.hasSuffix("```"), let firstLine = text.firstIndex(of: "\n") else { return text }
        return String(text[firstLine...].dropLast(3))
    }

    private static func checkFields(_ raw: JSONValue) throws(ManifestImportError) {
        if raw["web"] != nil { throw ManifestImportError(path: "web", reason: ManifestImportError.executorReason, needsExecutor: true) }
        for key in ["package", "files", "orbit.json"] where raw[key] != nil {
            throw ManifestImportError(path: key, reason: ManifestImportError.executorReason, needsExecutor: true)
        }
        guard let format = raw["formatVersion"] else { throw missing("formatVersion") }
        guard let version = format.int, version == 1 || version == 2 else {
            throw ManifestImportError(path: "formatVersion", reason: "must be 1 or 2")
        }
        for key in ["id", "name", "symbol", "tint"] {
            guard let value = raw[key] else { throw missing(key) }
            guard value.string != nil else { throw ManifestImportError(path: key, reason: "must be text") }
        }
        guard let number = raw["version"] else { throw missing("version") }
        guard number.int != nil else { throw ManifestImportError(path: "version", reason: "must be a whole number") }
        guard let bindings = raw["dataBindings"] else { throw missing("dataBindings") }
        guard let keys = bindings.array, keys.allSatisfy({ $0.string != nil }) else {
            throw ManifestImportError(path: "dataBindings", reason: "must be a list of data keys")
        }
        guard let widgets = raw["widgets"] else { throw missing("widgets") }
        guard widgets.object != nil else { throw ManifestImportError(path: "widgets", reason: "must be an object") }
        if version == 1, raw["layout"] == nil { throw missing("layout") }
        if version == 2, raw["layout"] != nil {
            throw ManifestImportError(path: "layout", reason: "needs formatVersion 1; formatVersion 2 without web is for widgets alone")
        }
        for (name, query) in (raw["queries"]?.object ?? [:]).sorted(by: { $0.key < $1.key }) where query["source"]?.string == ExecutorQuery.name {
            throw ManifestImportError(path: "queries.\(name)", reason: ManifestImportError.executorReason, needsExecutor: true)
        }
    }

    private static func checkNothingDropped(_ raw: JSONValue, _ manifest: MiniAppManifest) throws(ManifestImportError) {
        let dropped: [(String, Bool)] = [
            ("tint", manifest.tint == .named(.tint) && raw["tint"]?.string != MiniAppColor.Name.tint.rawValue),
            ("summary", manifest.summary == nil), ("state", manifest.state == nil), ("queries", manifest.queries == nil),
        ]
        for (key, gone) in dropped where gone && raw[key] != nil {
            throw ManifestImportError(path: key, reason: MiniAppValidator.unreadableMessage)
        }
        let families = Set(manifest.widgets.families.map(\.rawValue)).union(["background"]).union(manifest.widgets.unreadable)
        if let unknown = raw["widgets"]?.object?.keys.sorted().first(where: { !families.contains($0) }) {
            throw ManifestImportError(path: "widgets.\(unknown)", reason: "unknown or unreadable widget size")
        }
    }

    private static func missing(_ key: String) -> ManifestImportError {
        ManifestImportError(path: key, reason: "is missing")
    }

    private static func decodingFailure(_ error: any Error) -> ManifestImportError {
        guard let error = error as? DecodingError else { return ManifestImportError(reason: String(describing: error)) }
        let context: DecodingError.Context
        switch error {
        case .typeMismatch(_, let found), .valueNotFound(_, let found), .keyNotFound(_, let found), .dataCorrupted(let found): context = found
        @unknown default: return ManifestImportError(reason: error.localizedDescription)
        }
        let path = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        return ManifestImportError(path: path.isEmpty ? nil : path, reason: context.debugDescription)
    }
}

struct ManifestUse: Hashable, Sendable {
    var what: String
    var places: [String]
}

extension MiniAppManifest {
    var permissions: [Permission] {
        let needed = Set(dataBindings.compactMap(DataPermissions.permission(for:))).union(queryPermissions)
        return Permission.allCases.filter(needed.contains)
    }

    var actionCategories: [ActionCategory] {
        let used = Set(actionUses.compactMap { ActionCatalog.spec($0.what)?.category })
        return ActionCategory.allCases.filter(used.contains)
    }

    var actionUses: [ManifestUse] {
        uses { node in node.invocations.map(\.action) + (node.completeReminder == nil ? [] : ["reminders.setCompleted"]) }
    }

    var linkUses: [ManifestUse] {
        uses { node in
            (node.link.map { [Self.linkText($0.string)] } ?? []) + node.invocations.filter { $0.action == "system.openURL" }.compactMap { invocation in
                switch invocation.params["url"] {
                case .literal(let value)?: value.text.map(Self.linkText)
                case .input?: "A link you type in"
                case .data(let key)?: "A link from the data: \(key)"
                case nil: nil
                }
            }
        }
    }

    private static func linkText(_ link: String) -> String {
        link.hasPrefix("=") ? "A computed link: \(link.dropFirst())" : link
    }

    private func uses(_ find: (MiniAppNode) -> [String]) -> [ManifestUse] {
        let places = [("App", layout)] + widgets.families.compactMap { family in widgets[family].map { ("\(family.title) widget", $0) } }
        var uses: [ManifestUse] = []
        for (place, root) in places {
            for what in root.allNodes.flatMap(find) {
                if let index = uses.firstIndex(where: { $0.what == what }) {
                    if !uses[index].places.contains(place) { uses[index].places.append(place) }
                } else {
                    uses.append(ManifestUse(what: what, places: [place]))
                }
            }
        }
        return uses
    }
}
