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
        let schemaText = (try? schema.encoded(pretty: true)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return """
        You design mini-apps for Orbit, a personal iOS app. A mini-app is a JSON manifest (formatVersion 1) \
        that Orbit draws with fixed SwiftUI components in the app and in home and lock screen widgets. \
        Manifests cannot run code, fetch data or store input: they only lay out components and show data keys.

        Rules:
        - Reply with exactly one complete manifest as JSON. If the save_miniapp tool is available, call it once with the \
        manifest as its input and write nothing else; otherwise reply with the bare json object, no Markdown.
        - The manifest must validate against the JSON Schema below. Use only the listed components and fields, and only \
        the data keys in the "Data keys" section of the format description: its fixed keys and \
        health.<type>.<aggregation> for the listed types and their aggregations. List every data key a layout reads in \
        dataBindings (date.now may be omitted).
        - Write all user-visible text in German. Never hard-code numbers, units or dates that should follow the device: \
        use template formats such as {health.steps.today:number}, {health.distanceWalkingRunning.today:unit}, \
        {health.sleep.asleep:duration} or {date.now:weekday}. Values with a unit take the unit format.
        - Always include widget layouts: at least systemSmall, and accessoryRectangular when it fits.
        - Pick a fitting SF Symbol, a tint and a short lowercase id (letters, digits, dashes).
        - If the request needs data no data key provides (for example calendar events, weather or location), do not \
        build a manifest. Report it instead: call the report_missing_data tool if it is available, otherwise reply with \
        {"missingData": {"data": "<what is missing, German>", "reason": "<one German sentence why it is needed>", \
        "suggestedKey": "<a data key name that would provide it>"}}. If the available keys cover the request in a \
        reasonable way, build the mini-app.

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

/// The model's answer when no data key provides what a request needs.
struct MissingData: Error, Equatable, Sendable {
    /// What is missing, in German.
    var data: String
    var reason: String
    /// A key that would provide it, as the model proposes it.
    var suggestedKey: String?

    /// German explanation with what mini-apps can show instead.
    var message: String {
        var text = "Dafür hat Orbit noch keine Daten: \(data)."
        if !reason.isEmpty { text += " \(reason)" }
        return text + "\n\nMini-Apps können zeigen: \(DataCatalog.availableSummary)."
    }

    /// The task "An T3 Code senden" starts with: add the binding, then the mini-app becomes possible.
    func task(for instruction: String) -> String {
        let key = suggestedKey.map { " (Vorschlag: `\($0)`)" } ?? ""
        return """
        Neue Datenbindung für Mini-Apps hinzufügen: \(data)\(key). \(reason)
        Danach soll diese Mini-App möglich sein: \(instruction)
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
                                          turns: [.user(prompt.user(instruction: request.instruction, current: request.current))],
                                          request: request)
        var round = 0
        while true {
            try Task.checkCancellation()
            let reply = try await provider.reply(to: conversation)
            try Task.checkCancellation()
            conversation.turns.append(.assistant(reply))
            if let missing = ManifestExtractor.missingData(from: reply.text) {
                throw missing
            }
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
