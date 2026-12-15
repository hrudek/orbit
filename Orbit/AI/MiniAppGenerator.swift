import Foundation

/// What a generation writes: a declarative layout (formatVersion 1) or a web app (formatVersion 2).
enum MiniAppFormat: Sendable, Equatable {
    case layout, web

    var formatVersion: Int {
        self == .web ? MiniAppManifest.webFormatVersion : 1
    }
}

/// The prompts. The format description and the schema are the app's bundled copies of
/// `docs/miniapp-format.md` and `docs/miniapp.schema.json`, so the docs stay the only source.
struct MiniAppPrompt: Sendable {
    /// Version 1 only: the document without its "Web apps" section, the schema without `web`.
    var formatDocument: String
    var schema: JSONValue
    /// Version 2: the document's "Web apps" section and the schema for a web app.
    var webDocument: String
    var webSchema: JSONValue

    init(formatDocument: String, schema: JSONValue) {
        self.formatDocument = Self.versionOne(formatDocument)
        self.schema = Self.versionOne(schema)
        webDocument = Self.webSection(of: formatDocument)
        webSchema = Self.versionTwo(schema)
    }

    /// The validation schema (docs/miniapp.schema.json) without `web`, its `if`/`then`/`else` and formatVersion 2.
    static func versionOne(_ schema: JSONValue) -> JSONValue {
        guard case .object(var root) = schema else { return schema }
        for key in ["if", "then", "else"] { root[key] = nil }
        root["description"] = .string("formatVersion 1, revision 1.2. See docs/miniapp-format.md.")
        if case .object(var properties)? = root["properties"] {
            properties["web"] = nil
            properties["formatVersion"] = .object(["const": .int(1)])
            root["properties"] = .object(properties)
        }
        if case .object(var defs)? = root["$defs"] {
            defs["web"] = nil
            root["$defs"] = .object(defs)
        }
        if case .array(var required)? = root["required"], !required.contains(.string("layout")) {
            required.insert(.string("layout"), at: required.firstIndex(of: .string("widgets")) ?? required.endIndex)
            root["required"] = .array(required)
        }
        return .object(root)
    }

    /// The validation schema for a generated web app: formatVersion 2 with `web` required, and without what
    /// bridge version 1 cannot use: `layout` (the watch), `state`, `web.actions` and widgets. dataBindings names
    /// the sources the page reads, one key each.
    static func versionTwo(_ schema: JSONValue) -> JSONValue {
        guard case .object(var root) = schema else { return schema }
        for key in ["if", "then", "else"] { root[key] = nil }
        root["description"] = .string("formatVersion 2 web app. See the Web apps section of docs/miniapp-format.md.")
        if case .object(var properties)? = root["properties"] {
            for key in ["layout", "state"] { properties[key] = nil }
            properties["formatVersion"] = .object(["const": .int(MiniAppManifest.webFormatVersion)])
            properties["dataBindings"] = .object(["type": "array", "uniqueItems": true,
                                                  "items": .object(["enum": .array(webSourceKeys.map(JSONValue.string))])])
            properties["widgets"] = .object(["type": "object", "maxProperties": 0])
            root["properties"] = .object(properties)
        }
        if case .object(let defs)? = root["$defs"] {
            var kept = defs.filter { ["web", "symbolName", "color"].contains($0.key) }
            if case .object(var web)? = kept["web"], case .object(var webProperties)? = web["properties"] {
                webProperties["actions"] = nil
                web["properties"] = .object(webProperties)
                kept["web"] = .object(web)
            }
            root["$defs"] = .object(kept)
        }
        if case .array(var required)? = root["required"] {
            required.removeAll { $0 == .string("layout") }
            if !required.contains(.string("web")) { required.append(.string("web")) }
            root["required"] = .array(required)
        }
        return .object(root)
    }

    /// The data key a page lists in dataBindings to read each `orbit.data.get` source.
    static let webSourceKeys = ["calendar.today.count", "reminders.open.count"]

    /// The format document's "Web apps" section.
    static func webSection(of document: String) -> String {
        guard let start = document.range(of: "## Web apps\n"),
              let end = document.range(of: "\n## ", range: start.upperBound..<document.endIndex) else { return "" }
        return String(document[start.lowerBound..<end.lowerBound])
    }

    /// The format document as version 1 describes it: no "Web apps" section and no mention of version 2.
    static func versionOne(_ document: String) -> String {
        var text = document
            .replacingOccurrences(of: "(formatVersion 1 and 2, revision 2.0)", with: "(formatVersion 1, revision 1.2)")
            .replacingOccurrences(of: "; `2` is described under [Web apps](#web-apps)", with: "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix("- 2.0: ") }
            .joined(separator: "\n")
        if let start = text.range(of: "## Web apps\n"),
           let end = text.range(of: "\n## ", range: start.upperBound..<text.endIndex) {
            text.removeSubrange(start.lowerBound..<end.lowerBound)
        }
        return text
    }

    static func bundled(in bundle: Bundle = .main) throws -> MiniAppPrompt {
        guard let docURL = bundle.url(forResource: "miniapp-format", withExtension: "md"),
              let schemaURL = bundle.url(forResource: "miniapp.schema", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return MiniAppPrompt(formatDocument: try String(contentsOf: docURL, encoding: .utf8),
                             schema: try JSONValue.decode(Data(contentsOf: schemaURL)))
    }

    /// The full system prompt: everything, including every action's parameters.
    var system: String {
        system(interactive: true)
    }

    func system(format: MiniAppFormat, interactive: Bool) -> String {
        format == .web ? webSystem : system(interactive: interactive)
    }

    func schema(format: MiniAppFormat, interactive: Bool) -> JSONValue {
        format == .web ? webSchema : schema(interactive: interactive)
    }

    /// Without `interactive` the Actions section and the schema's per-action parameter rules shrink to a
    /// list of action ids, which keeps requests that only show data about half as large.
    func system(interactive: Bool) -> String {
        let schemaText = (try? schema(interactive: interactive).encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return """
        You design apps that run inside Orbit, a personal iOS app. Each app is a JSON manifest (formatVersion 1) \
        that Orbit draws with fixed SwiftUI components in the app and in home and lock screen widgets. \
        Manifests cannot run code or fetch data. They lay out components and show data keys, and they can request \
        actions: interactive components (button, quickLog, stepper, toggle, field, form) log to Health, add calendar \
        events or reminders, schedule notifications or change the app's own state, which keeps counters, \
        switches, notes and lists on the device. Orbit asks the owner before any action runs.

        Rules:
        - Reply with exactly one complete manifest as JSON. If the save_miniapp tool is available, call it once with the \
        manifest as its input and write nothing else; otherwise reply with the bare json object, no Markdown.
        - The manifest must validate against the JSON Schema below. Use only the listed components and fields, and only \
        the data keys in the "Data keys" section of the format description: its fixed keys and \
        health.<type>.<aggregation> for the listed types and their aggregations. List every data key a layout reads in \
        dataBindings (date.now may be omitted; state.<name> keys are declared in state instead).
        - Write all user-visible text in German. Never hard-code numbers, units or dates that should follow the device: \
        use template formats such as {health.steps.today:number}, {health.distanceWalkingRunning.today:unit}, \
        {health.sleep.asleep:duration} or {date.now:weekday}. Values with a unit take the unit format.
        - When the request asks to log, track, count, tick off, note or remind, use interactive components with actions \
        and state, only in layout (widgets are read-only). For logging, prefer one quickLog per common amount, a form \
        with a field for other amounts, and a button with an undo action. Use only the actions in the Actions section.
        - Always include widget layouts: at least systemSmall, and accessoryRectangular when it fits.
        - Pick a fitting SF Symbol, a tint and a short lowercase id (letters, digits, dashes).
        - If the request needs data no data key provides (for example calendar events, weather or location), do not \
        build a manifest. Report it instead: call the report_missing_data tool if it is available, otherwise reply with \
        {"missingData": {"data": "<what is missing, German>", "reason": "<one German sentence why it is needed>", \
        "suggestedKey": "<a data key name that would provide it>"}}. If the available keys cover the request in a \
        reasonable way, build the app.

        # Format description (docs/miniapp-format.md)

        \(interactive ? formatDocument : Self.withActionList(formatDocument))

        # JSON Schema (docs/miniapp.schema.json)

        \(schemaText)
        """
    }

    /// The system prompt for a web app: the rules, the page and the bridge, the "Web apps" section and the schema.
    var webSystem: String {
        let schemaText = (try? webSchema.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return """
        You design apps that run inside Orbit, a personal iOS app. Each app is a JSON manifest. This one is a web app \
        (formatVersion 2): its full-screen app is one HTML document in web.html, which Orbit shows in a web view. \
        The page gets the owner's reminders and calendar only through window.orbit. Build something personal, polished and useful at a glance, like a well-made iOS app.

        Rules:
        - Reply with exactly one complete manifest as JSON. If the save_miniapp tool is available, call it once with the \
        manifest as its input and write nothing else; otherwise reply with the bare json object, no Markdown.
        - The manifest must validate against the JSON Schema below: formatVersion 2, web.bridgeVersion 1, web.html. \
        Pick a fitting SF Symbol, a tint and a short lowercase id (letters, digits, dashes).
        - Set "widgets": {}: this app has no widgets. dataBindings lists "calendar.today.count" when the page reads \
        the calendar and "reminders.open.count" when it reads or writes reminders.
        - Write all user-visible text in German. Format dates and numbers with Intl and the locale "de-DE".

        \(Self.webGuide)

        # Format description (docs/miniapp-format.md)

        \(webDocument)

        # JSON Schema (docs/miniapp.schema.json, web app)

        \(schemaText)
        """
    }

    /// How a page is built and what `window.orbit` offers. One constant so it stays easy to align with the bridge.
    static let webGuide = """
    # The page (web.html)

    - One complete document: <!doctype html><html lang="de"><head>…</head><body>…</body></html>.
    - Self-contained by default so the page loads fast: CSS in <style>, JavaScript in <script>, icons as inline SVG.
    - The page may use the network over https. When a well-known library clearly makes the app better, above all for \
    charts, load it from a CDN by absolute https URL, for example \
    <script src="https://cdn.jsdelivr.net/npm/chart.js"></script>; web fonts and fetch to https APIs work too. Plain \
    http is blocked, and relative URLs load nothing.
    - Each app has its own persistent localStorage and IndexedDB: use them to keep the app's own settings and entries.
    - Links (<a href> and window.open) open in Safari; the page itself never navigates away.
    - For subpages use history.pushState and render on popstate: Orbit's Back then steps back inside the page.
    - Keep web.html small: aim for 64 KB at most (most apps need 10 to 30 KB); the hard limit is 262144 UTF-8 bytes.

    # window.orbit (bridgeVersion 1)

    Orbit defines window.orbit before the page's scripts run. This is the whole API; anything else is undefined:
    - await orbit.data.get({source: 'reminders'}) resolves to {source, access, counts: {open, today, overdue}, items, \
    lists}. items holds every open reminder, soonest due first (no due date last): {id, title, notes, due, dueHasTime, \
    priority (0 none, 1 high, 5 medium, 9 low), list, color, completed, completedAt}. Optional {includeCompleted: true} \
    adds completed ones after them, {list: 'Einkauf'} reads one list. lists is [{title, color, default}].
    - await orbit.data.get({source: 'calendar', from, to}) resolves to {source, access, today: {count, remaining}, \
    tomorrow: {count}, busyUntil, freeUntil, events, calendars}. events holds every event overlapping from…to (default: \
    today and the next 6 days; at most 400 days), by start: {id, title, start, end, allDay, location, notes, calendar, \
    color, recurring}. Optional {calendar: 'Arbeit'} reads one calendar. busyUntil is when the current event ends \
    (null when free), freeUntil when the next one starts. For "upcoming", filter events whose end is after now.
    - Writes run at once and resolve to the saved item: orbit.reminders.complete(id, done = true), \
    orbit.reminders.create({title, due?, notes?, list?, priority?}), orbit.reminders.update(id, patch), \
    orbit.calendar.create({title, start, end?, allDay?, location?, notes?, calendar?}), orbit.calendar.update(id, patch). \
    Dates you send are RFC 3339 (toISOString() works) or 'YYYY-MM-DD' for a whole day; in a patch null clears due, notes \
    or location. orbit.reminders.delete(id) and orbit.calendar.delete(id) first ask the user natively ("Do you really \
    want to do this?") and reject with error.code "cancelled" on no: don't ask again yourself.
    - After a write, update the screen right away and read again; orbit.data.subscribe(load) also calls load whenever \
    reminders or calendars change (in this page, another app or iCloud).
    - Orbit asks for Reminders or Calendar access on the first call. Without it access is "denied", counts are null and \
    the lists empty: show a calm German hint ("Erlaube Orbit den Zugriff in den Einstellungen"), never "null". Dates \
    Orbit returns are RFC 3339 strings with the device offset; pass them to new Date().
    - A rejected call has error.code "permission_denied", "not_found", "invalid_params", "rate_limited", "unavailable" \
    or "cancelled": show a short German hint, never a blank page. At most 60 calls in 10 seconds.
    - Health, shortcuts and notifications are not reachable from the page; keep the app's own entries in localStorage.
    - orbit.theme is {dark, tint, colors: {background, surface, text, secondary, tint}, radius, fontSize, css}. The \
    same values are CSS variables on <html>: --orbit-bg, --orbit-surface, --orbit-text, --orbit-secondary, \
    --orbit-tint, --orbit-radius, --orbit-font-size and --orbit-safe-top/right/bottom/left. window gets an \
    "orbit-theme" event when the theme changes (dark mode).
    - orbit.haptic(style) plays haptic feedback: "light", "medium", "heavy", "selection", "success" (default), \
    "warning" or "error". Use it sparingly, for a completed tap or a finished action, not on every touch.
    - orbit.app is {id, name, tint}. orbit.close() closes the app; Orbit already shows the app's name and a close \
    button above the page, so add your own only where finishing makes sense.

    Load the data on start and again on visibilitychange, and show a light placeholder while loading.

    # Design: an iOS app, not a website

    Orbit enforces the native basics on every page: a fixed viewport (no pinch or double-tap zoom), no text \
    selection outside inputs, no tap highlight or long-press callout. Don't fight them and don't add your own viewport.
    - Mobile first, one column, full screen. Orbit's baseline stylesheet pads <body> by --orbit-safe-*, the space its \
    floating bar and the system cover; keep that padding when you style body. The page scrolls vertically, never sideways.
    - No website chrome: no header with a logo, no nav bar, no footer, no "Willkommen bei …", no hero banner. Orbit \
    already shows the app's name; start with the content (a headline number, today's list).
    - Native patterns: grouped lists of rows, a section header above each group, actions as visible buttons (no swipe \
    gestures, no hover-only UI, no right-click menus), a form or a sheet-like subpage for adding.
    - Light and dark: build on the --orbit-* colors, var(--orbit-tint) as the accent. Text 13 px or larger \
    (body 17 px), touch targets at least 44 px high, subtle transitions.
    - Real data through window.orbit: show a loading state first (.orbit-loading), an empty state when there is \
    nothing (.orbit-empty), and a calm hint on errors or missing access. Never placeholder or invented data.

    # Component kit (always loaded, use these classes instead of inventing styles)

    - .orbit-title (large title), .orbit-section-header (small caps label above a group), .orbit-stack (column, 16 px gap).
    - .orbit-list holds .orbit-row items (div, button, a or label), separated like iOS. Inside a row: \
    .orbit-row-body with .orbit-row-title and .orbit-row-detail, and .orbit-row-accessory at the end.
    - .orbit-card (surface, rounded, padded) for a stat or a group that is not a list.
    - .orbit-button (tint, primary), .orbit-button.secondary, .orbit-button.destructive; 44 px high.
    - .orbit-input on input, select and textarea; .orbit-checkbox on <input type="checkbox">: a round iOS \
    checkmark. Put it in a label.orbit-row so the whole row is the touch target.
    - .orbit-empty (centered hint, an optional <strong> title), .orbit-loading (pulsing placeholder text).
    - .orbit-safe, .orbit-safe-top, .orbit-safe-bottom: safe-area padding for fixed or full-bleed elements.
    Add page CSS only for what the kit lacks (a chart, a progress ring), using the --orbit-* variables.

    Reference (from the bundled Agenda app):
    <h1 class="orbit-title">Heute</h1>
    <h2 class="orbit-section-header">Erinnerungen</h2>
    <div class="orbit-list" id="reminders"><p class="orbit-row orbit-loading">Lädt …</p></div>
    <script>
    const list = document.getElementById("reminders");
    function row(item) {
      const label = document.createElement("label");
      label.className = "orbit-row";
      const box = Object.assign(document.createElement("input"), {type: "checkbox", className: "orbit-checkbox"});
      const body = document.createElement("span");
      body.className = "orbit-row-body";
      body.append(Object.assign(document.createElement("span"), {className: "orbit-row-title", textContent: item.title}));
      if (item.due) body.append(Object.assign(document.createElement("span"), {className: "orbit-row-detail",
        textContent: new Date(item.due).toLocaleString("de-DE", {weekday: "short", hour: "2-digit", minute: "2-digit"})}));
      box.addEventListener("change", () => orbit.reminders.complete(item.id, box.checked).catch(() => { box.checked = !box.checked; }));
      label.append(box, body);
      return label;
    }
    async function load() {
      try {
        const data = await orbit.data.get({source: "reminders"});
        list.replaceChildren(...(data.items.length ? data.items.map(row) : [Object.assign(document.createElement("div"),
          {className: "orbit-empty", textContent: data.access === "denied" ? "Erlaube Orbit den Zugriff in den Einstellungen." : "Alles erledigt."})]));
      } catch (error) { list.replaceChildren(Object.assign(document.createElement("div"), {className: "orbit-empty", textContent: "Gerade nicht erreichbar."})); }
    }
    load(); orbit.data.subscribe(load);
    document.addEventListener("visibilitychange", () => { if (!document.hidden) load(); });
    </script>

    # Before you finish, check

    - [ ] No logo header, footer, welcome text or viewport tag of your own; content starts at the top.
    - [ ] Kit classes for lists, rows, cards, buttons, inputs and checkboxes; page CSS only for the rest.
    - [ ] One column at 375 px width, nothing scrolls sideways, touch targets 44 px, text 13 px or larger.
    - [ ] Loading, empty, denied and error states, all in German; real data from window.orbit, nothing invented.
    - [ ] Every action is a visible button or checkbox; nothing depends on hover or swipe.
    - [ ] Colors only from --orbit-* (works in light and dark).
    """

    static let actionsBegin = "<!-- actions:begin -->\n"
    static let actionsEnd = "\n<!-- actions:end -->"

    /// The format document with the generated Actions section replaced by the action ids.
    static func withActionList(_ document: String) -> String {
        guard let begin = document.range(of: actionsBegin), let end = document.range(of: actionsEnd),
              begin.upperBound <= end.lowerBound else { return document }
        let list = "Available action ids (ask for an interactive app to get their parameters): "
            + ActionCatalog.actions.map(\.id).joined(separator: ", ") + "."
        return document.replacingCharacters(in: begin.upperBound..<end.lowerBound, with: list)
    }

    /// Without `interactive` the invocation keeps only the list of action ids, not each action's parameter rules.
    func schema(interactive: Bool) -> JSONValue {
        guard !interactive, case .object(var root) = schema, case .object(var defs)? = root["$defs"],
              case .object(var invocation)? = defs["invocation"] else { return schema }
        invocation["allOf"] = nil
        defs["invocation"] = .object(invocation)
        root["$defs"] = .object(defs)
        return .object(root)
    }

    /// Words that ask for a mini-app that writes, in English and German (lowercase word prefixes).
    static let interactiveWords = [
        "log", "track", "record", "add", "enter", "tap", "button", "count", "counter", "toggle", "checklist", "tick",
        "note", "form", "input", "save", "remind", "notif", "timer", "schedule", "shortcut", "undo", "drink", "journal",
        "eintrag", "erfass", "protokoll", "hinzufüg", "zähl", "knopf", "taste", "schalter", "abhak", "liste", "notiz",
        "eingab", "speicher", "erinner", "benachricht", "kurzbefehl", "rückgängig", "trink", "tagebuch", "notier", "aufschreib",
    ]

    /// Whether a request needs the full action reference: the mini-app being changed already has actions or
    /// state, or the instruction asks for something it would write.
    static func isInteractive(instruction: String, current: MiniAppManifest?) -> Bool {
        if let current, current.isInteractive || current.state?.isEmpty == false { return true }
        let words = instruction.lowercased().split { !$0.isLetter }
        return words.contains { word in interactiveWords.contains { word.hasPrefix($0) } }
    }

    /// Whole words that ask for a widget, the watch, or an app that logs to Health or keeps counts for widgets: only
    /// declarative layouts reach widgets and the watch. Ticking off reminders is a web app (the bridge writes them).
    static let layoutWords: Set<String> = [
        "widget", "widgets", "lockscreen", "homescreen", "watch", "complication", "complications",
        "log", "logs", "logging", "track", "tracker", "tracking", "record", "count", "counter", "counting",
        "undo", "journal", "drink", "drinks",
    ]

    /// German stems, matched as word prefixes because German inflects them.
    static let layoutStems = [
        "widget", "sperrbildschirm", "homebildschirm", "startbildschirm", "komplikation", "eintrag", "erfass",
        "protokollier", "zähl", "tagebuch", "notier", "aufschreib", "trinken", "trinke", "trinkt",
    ]

    /// A web app for new apps and dashboards; a layout for widgets, apps that write, and edits of a layout app.
    static func format(instruction: String, current: MiniAppManifest?) -> MiniAppFormat {
        if let current { return current.isWebApp ? .web : .layout }
        let text = instruction.lowercased()
        if text.contains("lock screen") || text.contains("home screen") || text.contains("apple watch") { return .layout }
        let words = text.split { !$0.isLetter }.map(String.init)
        let declarative = words.contains { word in
            layoutWords.contains(word) || layoutStems.contains { word.hasPrefix($0) }
        }
        return declarative ? .layout : .web
    }

    func user(instruction: String, current: MiniAppManifest?) -> String {
        guard let current, let json = try? current.encoded() else {
            return "Create a new app:\n\(instruction)"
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

    /// Added to the system prompt when T3 Code is connected and the request is not routed already.
    static let handOffRule = """
    # Too big for one manifest
    A coding agent (T3 Code) on the owner's server can build bigger apps: several screens or flows, nontrivial \
    logic, external APIs or integrations, games, larger apps that manage records. If the request is one of those, \
    or you cannot build it well as one manifest, do not write a manifest. Call the hand_off_to_t3_code tool if it \
    is available, otherwise reply with {"handOff": {"reason": "<one short English sentence why>"}}. Simple apps and \
    dashboards that show existing data, such as steps from Health or today's events, you build yourself.
    """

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

    /// Explanation with what mini-apps can show instead.
    var message: String {
        var text = "Orbit has no data for that yet: \(data)."
        if !reason.isEmpty { text += " \(reason)" }
        return text + "\n\nApps can show: \(DataCatalog.availableSummary)."
    }

    /// The task "An T3 Code senden" starts with: add the binding, then the mini-app becomes possible.
    func task(for instruction: String) -> String {
        let key = suggestedKey.map { " (Vorschlag: `\($0)`)" } ?? ""
        return """
        Neue Datenbindung für Apps hinzufügen: \(data)\(key). \(reason)
        Danach soll diese App möglich sein: \(instruction)
        """
    }
}

/// What to generate and where the result goes.
struct MiniAppRequest: Sendable {
    enum Target: Sendable, Equatable {
        /// A new mini-app; its id must not collide with these (the build queue checks again when it saves).
        case new(existingIDs: Set<String>)
        /// Replaces the mini-app with this id; the result gets the next version.
        case replace(id: String, version: Int)
    }

    var instruction: String
    /// The manifest to change: the saved one, or the draft being refined.
    var current: MiniAppManifest?
    var target: Target
    /// The model may answer that T3 Code should build it instead (see `BuildRouter`).
    var allowsHandOff = false
}

/// Asks the provider for a manifest, decodes it leniently, validates it and sends the problems back
/// for up to `maxRepairs` more rounds.
struct MiniAppGenerator: Sendable {
    var provider: any AIProvider
    var prompt: MiniAppPrompt
    var maxRepairs = 2
    /// Whether new apps and dashboards become web apps. Apple Intelligence writes layouts only: it builds its own
    /// short prompt for version 1.
    var webApps = false

    /// Where a generation is: the model writes, Orbit checks the result.
    enum Step: Sendable, Equatable {
        case writing, validating
    }

    func generate(_ request: MiniAppRequest, progress: @escaping @Sendable (Step) -> Void = { _ in }) async throws -> MiniAppManifest {
        if !webApps, request.current?.isWebApp == true { throw AIError.webAppOnDevice }
        let format = webApps ? MiniAppPrompt.format(instruction: request.instruction, current: request.current) : .layout
        let interactive = MiniAppPrompt.isInteractive(instruction: request.instruction, current: request.current)
        // A web page is large: one repair round with the validator's issues, not more.
        let maxRepairs = format == .web ? min(maxRepairs, 1) : maxRepairs
        var system = prompt.system(format: format, interactive: interactive)
        if request.allowsHandOff { system += "\n\n" + MiniAppPrompt.handOffRule }
        var conversation = AIConversation(system: system,
                                          turns: [.user(prompt.user(instruction: request.instruction, current: request.current))],
                                          request: request, schema: prompt.schema(format: format, interactive: interactive))
        var round = 0
        var validBeforeDesignRepair: MiniAppManifest?
        while true {
            do {
                try Task.checkCancellation()
                progress(.writing)
                let reply = try await provider.reply(to: conversation)
                try Task.checkCancellation()
                progress(.validating)
                conversation.turns.append(.assistant(reply))
                if let missing = ManifestExtractor.missingData(from: reply.text) {
                    throw missing
                }
                if request.allowsHandOff, let handOff = ManifestExtractor.handOff(from: reply.text) {
                    throw handOff
                }
                let issues: [String]
                var designErrors: [String] = []
                switch ManifestExtractor.manifest(from: reply.text) {
                case .success(var manifest):
                    Self.apply(request.target, to: &manifest)
                    issues = Self.issues(in: manifest, format: format)
                    designErrors = Self.designErrors(in: manifest)
                    if issues.isEmpty, designErrors.isEmpty || round >= maxRepairs { return manifest }
                    if issues.isEmpty, validBeforeDesignRepair == nil { validBeforeDesignRepair = manifest }
                case .failure(let failure):
                    issues = [failure.issue]
                }
                guard round < maxRepairs else { throw AIError.invalidOutput(issues) }
                round += 1
                conversation.turns.append(.repair(prompt.repair(issues + designErrors)))
            } catch {
                guard let validBeforeDesignRepair, !Task.isCancelled else { throw error }
                return validBeforeDesignRepair
            }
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

    static func issues(in manifest: MiniAppManifest, format: MiniAppFormat) -> [String] {
        guard manifest.formatVersion == format.formatVersion else {
            return format == .web
                ? ["formatVersion: must be 2; write the app as a web app in web.html"]
                : ["formatVersion: must be 1; write the app as a layout"]
        }
        var issues = MiniAppValidator.issues(in: manifest).map(\.description)
        if let web = manifest.web {
            issues += webIssues(in: web)
        } else if manifest.widgets.families.isEmpty {
            issues.append("widgets: add at least a systemSmall layout so the app can be picked in the widget")
        }
        return issues
    }

    static func designErrors(in manifest: MiniAppManifest) -> [String] {
        MiniAppDesign.issues(in: manifest).filter { $0.severity == .error }.map(\.description)
    }

    static func webIssues(in web: MiniAppWeb) -> [String] {
        let page = web.html.lowercased().replacingOccurrences(of: " ", with: "")
        var issues: [String] = []
        if ["src=\"http://", "src='http://", "url(http://", "url(\"http://", "url('http://"].contains(where: page.contains) {
            issues.append("web.html: plain http is blocked; load files over https")
        }
        if !web.actions.isEmpty {
            issues.append("web.actions: bridge version 1 cannot run actions yet; leave actions out")
        }
        return issues
    }
}
