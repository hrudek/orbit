import Foundation

/// The prompts. The format description and the schema are the app's bundled copies of
/// `docs/miniapp-format.md` and `docs/miniapp.schema.json`, so the docs stay the only source.
struct MiniAppPrompt: Sendable {
    var formatDocument: String
    var schema: JSONValue

    static func bundled(in bundle: Bundle = .main) throws -> MiniAppPrompt {
        guard let docURL = bundle.url(forResource: "miniapp-format", withExtension: "md"),
              let schemaURL = bundle.url(forResource: "miniapp.schema", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return MiniAppPrompt(formatDocument: try String(contentsOf: docURL, encoding: .utf8),
                             schema: try JSONValue.decode(Data(contentsOf: schemaURL)))
    }

    var system: String {
        let keys = DataKey.catalog.keys.sorted().map { "- `\($0)` (\(DataKey.catalog[$0]!.rawValue))" }.joined(separator: "\n")
        let schemaText = (try? schema.encoded(pretty: true)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return """
        You design mini-apps for Orbit, a personal iOS app. A mini-app is a JSON manifest (formatVersion 1) \
        that Orbit draws with fixed SwiftUI components in the app and in home and lock screen widgets. \
        Manifests cannot run code, fetch data or store input: they only lay out components and show the data keys below.

        Rules:
        - Reply with exactly one complete manifest as JSON. If the save_miniapp tool is available, call it once with the \
        manifest as its input and write nothing else; otherwise reply with the bare json object, no Markdown.
        - The manifest must validate against the JSON Schema below. Use only the listed components, fields and data keys, \
        and list every data key a layout reads in dataBindings (date.now may be omitted).
        - Write all user-visible text in German. Never hard-code numbers or dates that should follow the device: \
        use template formats such as {health.steps.today:number} or {date.now:weekday}.
        - Always include widget layouts: at least systemSmall, and accessoryRectangular when it fits.
        - Pick a fitting SF Symbol, a tint and a short lowercase id (letters, digits, dashes).
        - If the request needs data Orbit does not provide, build the closest useful mini-app from the available keys \
        and say what is missing in summary.

        Available data keys:
        \(keys)

        # Format description (docs/miniapp-format.md)

        \(formatDocument)

        # JSON Schema (docs/miniapp.schema.json)

        \(schemaText)
        """
    }

    func user(instruction: String, current: MiniAppManifest?) -> String {
        guard let current, let json = try? current.encoded() else {
            return "Create a new mini-app:\n\(instruction)"
        }
        return """
        This is the current manifest:
        ```json
        \(String(decoding: json, as: UTF8.self))
        ```
        Change it as follows and reply with the complete new manifest:
        \(instruction)
        """
    }

    func repair(_ issues: [String]) -> String {
        """
        The manifest is not valid yet:
        \(issues.map { "- \($0)" }.joined(separator: "\n"))
        Fix every point and reply with the complete corrected manifest.
        """
    }
}

/// What to generate and where the result goes.
struct MiniAppRequest: Sendable {
    enum Target: Sendable, Equatable {
        /// A new mini-app; its id must not collide with these.
        case new(existingIDs: Set<String>)
        /// Replaces the mini-app with this id; the result gets the next version.
        case replace(id: String, version: Int)
    }

    var instruction: String
    /// The manifest to change: the saved one, or the draft being refined.
    var current: MiniAppManifest?
    var target: Target
}

/// Asks the provider for a manifest, decodes it leniently, validates it and sends the problems back
/// for up to `maxRepairs` more rounds.
struct MiniAppGenerator: Sendable {
    var provider: any AIProvider
    var prompt: MiniAppPrompt
    var maxRepairs = 2

    func generate(_ request: MiniAppRequest) async throws -> MiniAppManifest {
        var conversation = AIConversation(system: prompt.system,
                                          turns: [.user(prompt.user(instruction: request.instruction, current: request.current))])
        var round = 0
        while true {
            try Task.checkCancellation()
            let reply = try await provider.reply(to: conversation)
            try Task.checkCancellation()
            conversation.turns.append(.assistant(reply))
            let issues: [String]
            switch ManifestExtractor.manifest(from: reply.text) {
            case .success(var manifest):
                Self.apply(request.target, to: &manifest)
                issues = Self.issues(in: manifest)
                if issues.isEmpty { return manifest }
            case .failure(let failure):
                issues = [failure.issue]
            }
            guard round < maxRepairs else { throw AIError.invalidOutput(issues) }
            round += 1
            conversation.turns.append(.repair(prompt.repair(issues)))
        }
    }

    /// The host decides the id and version: an edit keeps its id, a new mini-app never overwrites another.
    static func apply(_ target: MiniAppRequest.Target, to manifest: inout MiniAppManifest) {
        switch target {
        case .replace(let id, let version):
            manifest.id = id
            manifest.version = version + 1
        case .new(let existing):
            manifest.version = 1
            guard existing.contains(manifest.id) else { return }
            let base = String(manifest.id.prefix(60))
            var suffix = 2
            while existing.contains("\(base)-\(suffix)") { suffix += 1 }
            manifest.id = "\(base)-\(suffix)"
        }
    }

    static func issues(in manifest: MiniAppManifest) -> [String] {
        var issues = MiniAppValidator.issues(in: manifest).map(\.description)
        if manifest.widgets.families.isEmpty {
            issues.append("widgets: add at least a systemSmall layout so the mini-app can be picked in the widget")
        }
        return issues
    }
}
