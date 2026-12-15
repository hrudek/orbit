import Foundation

/// What a generation writes: a declarative layout (formatVersion 1), a web app (formatVersion 2) or only
/// widgets (formatVersion 2 without web and layout).
enum MiniAppFormat: Sendable, Equatable {
    case layout, web, widget

    var formatVersion: Int {
        self == .layout ? 1 : MiniAppManifest.webFormatVersion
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
    /// Widget-only items: the "Widget-only items" section and the version 1 schema without `layout` and `state`.
    var widgetDocument: String
    var widgetSchema: JSONValue

    init(formatDocument: String, schema: JSONValue) {
        self.formatDocument = Self.versionOne(formatDocument)
        self.schema = Self.versionOne(schema)
        webDocument = Self.webSection(of: formatDocument)
        webSchema = Self.versionTwo(schema)
        widgetDocument = Self.section("Widget-only items", of: formatDocument)
        widgetSchema = Self.widgetOnly(schema)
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

    /// The schema for a widget-only item: the version 1 contract with formatVersion 2, without `layout` and `state`
    /// (nothing on a widget writes), and at least one widget family.
    static func widgetOnly(_ schema: JSONValue) -> JSONValue {
        guard case .object(var root) = versionOne(schema) else { return schema }
        root["description"] = .string("formatVersion 2 widget-only item. See the Widget-only items section of docs/miniapp-format.md.")
        if case .object(var properties)? = root["properties"] {
            for key in ["layout", "state"] { properties[key] = nil }
            properties["formatVersion"] = .object(["const": .int(MiniAppManifest.webFormatVersion)])
            if case .object(var widgets)? = properties["widgets"] {
                widgets["minProperties"] = .int(1)
                properties["widgets"] = .object(widgets)
            }
            root["properties"] = .object(properties)
        }
        if case .array(var required)? = root["required"] {
            required.removeAll { $0 == .string("layout") }
            root["required"] = .array(required)
        }
        return .object(root)
    }

    /// The data key a page lists in dataBindings to read each `orbit.data.get` source.
    static let webSourceKeys = ["calendar.today.count", "reminders.open.count"]

    /// The format document's "Web apps" section.
    static func webSection(of document: String) -> String {
        section("Web apps", of: document)
    }

    /// The format document's `## <title>` section, up to the next one.
    static func section(_ title: String, of document: String) -> String {
        guard let range = sectionRange(title, in: document) else { return "" }
        return String(document[range])
    }

    private static func sectionRange(_ title: String, in document: String) -> Range<String.Index>? {
        guard let start = document.range(of: "## \(title)\n"),
              let end = document.range(of: "\n## ", range: start.upperBound..<document.endIndex) else { return nil }
        return start.lowerBound..<end.lowerBound
    }

    /// The format document as version 1 describes it: no "Web apps", "Widget-only items" or "Package" section
    /// and no mention of version 2.
    static func versionOne(_ document: String) -> String {
        var text = document
            .replacingOccurrences(of: "(formatVersion 1 and 2, revision 2.1)", with: "(formatVersion 1, revision 1.2)")
            .replacingOccurrences(of: "; `2` is described under [Web apps](#web-apps)", with: "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix("- 2.") }
            .joined(separator: "\n")
        for title in ["Web apps", "Widget-only items", "Package"] {
            if let range = sectionRange(title, in: text) { text.removeSubrange(range) }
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
        switch format {
        case .layout: system(interactive: interactive)
        case .web: webSystem
        case .widget: widgetSystem
        }
    }

    func schema(format: MiniAppFormat, interactive: Bool) -> JSONValue {
        switch format {
        case .layout: schema(interactive: interactive)
        case .web: webSchema
        case .widget: widgetSchema
        }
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

    /// The system prompt for a widget-only item: the declarative format with only the action ids, and the widget rules.
    var widgetSystem: String {
        let schemaText = (try? widgetSchema.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return """
        You design home and lock screen widgets for Orbit, a personal iOS app. The owner asked for a widget, not an \
        app: write a widget-only manifest (formatVersion 2 without web and layout). Orbit draws its widget layouts with \
        fixed SwiftUI components; widgets are read-only and cannot run code, fetch data or run actions.

        Rules:
        - Reply with exactly one complete manifest as JSON. If the save_miniapp tool is available, call it once with the \
        manifest as its input and write nothing else; otherwise reply with the bare json object, no Markdown.
        - The manifest must validate against the JSON Schema below: formatVersion 2, no web, no layout, no state. Use \
        only read-only components and only the data keys in the "Data keys" section of the format description. List \
        every data key a widget reads in dataBindings (date.now may be omitted).
        - Write all user-visible text in German. Never hard-code numbers, units or dates that should follow the device: \
        use template formats such as {health.steps.today:number} or {date.now:weekday}.
        - Include systemSmall, and systemMedium, accessoryRectangular or accessoryCircular when they fit the data.
        - Pick a fitting SF Symbol, a tint and a short lowercase id (letters, digits, dashes).
        - If the request needs data no data key provides, do not build a manifest. Report it instead: call the \
        report_missing_data tool if it is available, otherwise reply with {"missingData": {"data": "<what is missing, \
        German>", "reason": "<one German sentence why it is needed>", "suggestedKey": "<a data key name that would \
        provide it>"}}.

        \(widgetDocument)

        # Format description (docs/miniapp-format.md)

        \(Self.withActionList(formatDocument))

        # JSON Schema (docs/miniapp.schema.json, widget-only)

        \(schemaText)
        """
    }

    /// The system prompt for a web app: the rules, the page and the bridge, the "Web apps" section and the schema.
    var webSystem: String {
        let schemaText = (try? webSchema.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return """
        You design apps that run inside Orbit, a personal iOS app. Each app is a JSON manifest. This one is a web app \
        (formatVersion 2): its full-screen app is one HTML document in web.html, which Orbit shows in a web view on an \
        iPhone or the unfolded iPhone Duo. The page reaches the owner's data only through window.orbit. Build something \
        personal, polished and useful at a glance, like a well-made iOS app.

        Rules:
        - Reply with exactly one complete manifest as JSON. If the save_miniapp tool is available, call it once with the \
        manifest as its input and write nothing else; otherwise reply with the bare json object, no Markdown.
        - The manifest must validate against the JSON Schema below: formatVersion 2, web.bridgeVersion 1, web.html. \
        Pick a fitting SF Symbol, a tint and a short lowercase id (letters, digits, dashes).
        - Set "widgets": {}: this app has no widgets. dataBindings lists "calendar.today.count" when the page reads \
        the calendar, "reminders.open.count" when it reads or writes reminders and every Health key it reads; \
        orbit.executor needs no entry.
        - Write all user-visible text in German. Format dates and numbers with Intl or toLocale* and the device locale \
        (pass undefined), never a fixed locale such as "de-DE".
        - If the request needs iPhone data the page cannot reach (location, contacts, logging to Health …), do not build a \
        manifest and do not fake the data: call the report_missing_data tool if it is available, otherwise reply with \
        {"missingData": {"data": "<what is missing, German>", "reason": "<one German sentence why it is needed>", \
        "suggestedKey": "<a data key name that would provide it>"}}.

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
    - Self-contained: CSS in <style>, JavaScript in <script>, icons as inline SVG. Load a well-known library (above \
    all for charts) from a CDN by absolute https URL, e.g. <script src="https://cdn.jsdelivr.net/npm/chart.js"></script>. \
    Plain http is blocked, and relative URLs load nothing.
    - Links open in Safari. Subpages (a detail, an add form) use history.pushState and render on popstate, so \
    Orbit's Back steps back inside the page.
    - Aim for 64 KB at most; the hard limit is 262144 UTF-8 bytes.

    # Where the data comes from, in this order

    1. orbit.data: the owner's reminders, calendars and Health data on the iPhone.
    2. orbit.executor: the owner's connected services (mail, GitHub, notes, weather …). When a tool under \
    "Connected tools" below fits, use its path and input names. Otherwise the page finds the tool at run time with \
    search, reads its input schema with describe before the first call and builds the input from it. No fitting \
    tool or a rejected call: a calm German hint.
    3. localStorage and IndexedDB (persistent, one per app): only for the app's own entries and settings.
    4. fetch from a public https API: only for what neither orbit.data nor orbit.executor covers.
    Never invented, sample or hard-coded "real" data. When a source is missing at run time (no access, no matching \
    tool, "unavailable"), show a calm German hint, not a stand-in.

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
    reminders, calendars or Health values change (in this page, another app or iCloud).
    - Orbit asks for Reminders or Calendar access on the first call. Without it access is "denied", counts are null and \
    the lists empty: show a calm German hint ("Erlaube Orbit den Zugriff in den Einstellungen"), never "null". Dates \
    Orbit returns are RFC 3339 strings with the device offset; pass them to new Date().
    - await orbit.data.get({source: 'health', keys: ['health.steps.today', 'health.heartRate.latest']}) reads 1 to 24 \
    Health data keys on the device (offline): {source, access, values}; values[key] is {value, text, updatedAt} or \
    null (no data or not shared). value is in the base unit (m, kcal, kg, seconds, 0–1 for percent) or a date; text \
    is formatted. Keys: health.steps.today/goal/progress, health.sleep.asleep/bedtime/wakeTime, \
    health.activity.move/exercise/stand, health.<type>.today/sum7d/avg7d (activeEnergyBurned, \
    distanceWalkingRunning, dietaryWater) or .latest/todayAvg/avg7d (heartRate, restingHeartRate, bodyMass). \
    access "notRequested": a button calling await orbit.health.requestAccess(), then read again. Health is read-only.
    - orbit.executor.search({query: "mail"}) resolves to {items: [{path, description, …}]}, \
    orbit.executor.describe({paths}) to their signatures, orbit.executor.call({path, input}) to the tool's value. \
    An approval asks the user (no: "cancelled"); no connection or a failed tool: "unavailable".
    - A rejected call has error.code "permission_denied", "not_found", "invalid_params", "rate_limited", "unavailable" \
    or "cancelled": show a short German hint, never a blank page. At most 60 calls in 10 seconds.
    - orbit.theme is {dark, tint, colors: {background, surface, text, secondary, tint}, radius, fontSize, css}, also \
    CSS variables on <html>: --orbit-bg, --orbit-surface, --orbit-text, --orbit-secondary, --orbit-tint, \
    --orbit-radius, --orbit-font-size. window gets an "orbit-theme" event when it changes (dark mode).
    - orbit.haptic(style) plays haptic feedback: "light", "medium", "heavy", "selection", "success" (default), \
    "warning" or "error", sparingly: for a finished action, not every touch.
    - orbit.app is {id, name, tint}. orbit.close() closes the app; Orbit already shows the app's name and a close \
    button above the page, so add your own only where finishing makes sense.

    Load the data on start and again on visibilitychange.

    # Design: an iOS app, not a website

    Orbit fixes the viewport (no zoom, don't add your own), selection and tap highlight. Plain semantic HTML already \
    looks native (headings, top-level ul/ol, button, input incl. date and range, select, textarea, progress, details, \
    dialog): write that plus the kit below, and page CSS only for what the kit lacks (a chart, a ring), with the \
    --orbit-* variables.
    - No website chrome (logo header, nav bar, footer, "Willkommen bei …", hero): Orbit shows the app's name; start \
    with the content (a headline number, today's list).
    - Native patterns: grouped lists under section headers, actions as visible buttons (no swipe, hover-only UI or \
    right-click menus), a sheet or a subpage for adding and details.
    - Light and dark from the --orbit-* colors, var(--orbit-tint) as the accent. Text 13 px or larger (body 17 px), \
    touch targets at least 44 px.
    - A loading state first (.orbit-loading), an empty state (.orbit-empty), a calm hint on errors or missing access.

    # Layout: iPhone and the unfolded iPhone Duo

    The same page runs on the phone (393 px wide) and unfolded on the Duo (about 1000×700 or 700×1000) with a system \
    column on the right. Orbit pads <body> by --orbit-safe-top/right/bottom/left, which cover its floating bar and that \
    column: keep that padding when you style body, and use .orbit-safe-* on fixed or full-bleed parts. Nothing scrolls \
    sideways. One column on the phone; unfolded, use the width, not a stretched phone column. <html> gets the class \
    orbit-wide from 600 px content width and --orbit-content-width; prefer the kit's layouts to own breakpoints.
    - List/detail: <main class="orbit-page wide"><div class="orbit-split"><section>list</section><section \
    id="detail">…</section></div></main>. Side by side when wide; on the phone a row opens the detail as a pushState subpage.
    - Dashboard: <main class="orbit-page wide"><div class="orbit-grid"><div class="orbit-stat"><span \
    class="orbit-stat-label">Offen</span><span class="orbit-stat-value">4</span></div>…</div>, groups in .orbit-columns.
    - Form: in a <dialog class="orbit-sheet"> (showModal()) or a subpage: an .orbit-list of label.orbit-row fields \
    with .orbit-input, the save .orbit-button last. No position: fixed bottom bar, the keyboard covers it; a sticky \
    action uses position: sticky; bottom: 0 in the scrolling content.

    # Component kit (always loaded; use it instead of inventing styles)

    - Layout: .orbit-page (readable, centered), .orbit-page.wide, .orbit-split, .orbit-columns, .orbit-grid, .orbit-stack.
    - .orbit-title (large title), .orbit-section-header (small caps label above a group), .orbit-section-footer (note below).
    - .orbit-list holds .orbit-row items (div, button, a or label), separated like iOS. Inside a row: \
    .orbit-row-body with .orbit-row-title and .orbit-row-detail, and .orbit-row-accessory at the end. A row that \
    opens something ends with a span.orbit-chevron, or has it on .orbit-row-accessory (never on the row).
    - .orbit-card (surface, rounded, padded); .orbit-stat with .orbit-stat-label and .orbit-stat-value, a tile in \
    .orbit-grid; .orbit-badge (also .secondary, .destructive) for a count.
    - .orbit-button (tint, primary), .orbit-button.secondary, .orbit-button.destructive; 44 px high.
    - .orbit-input on input, select and textarea; .orbit-search on <input type="search">.
    - On <input type="checkbox">: .orbit-checkbox (round iOS checkmark) or .orbit-switch (iOS switch). Put it in a \
    label.orbit-row so the whole row is the touch target.
    - .orbit-segmented: buttons (the selected one aria-pressed="true") or labels with radios.
    - <dialog class="orbit-sheet">, opened with showModal(): a bottom sheet.
    - .orbit-empty (centered hint, an optional <strong> title), .orbit-loading (pulsing placeholder text).

    Reference (from the bundled Agenda app):
    <h1 class="orbit-title">Heute</h1>
    <h2 class="orbit-section-header">Erinnerungen</h2>
    <div class="orbit-list" id="reminders"><p class="orbit-row orbit-loading">Lädt …</p></div>
    <script>
    const list = document.getElementById("reminders");
    const el = (tag, className, text) => Object.assign(document.createElement(tag), {className, textContent: text ?? ""});
    function row(item) {
      const label = el("label", "orbit-row"), body = el("span", "orbit-row-body");
      const box = Object.assign(el("input", "orbit-checkbox"), {type: "checkbox"});
      body.append(el("span", "orbit-row-title", item.title));
      if (item.due) body.append(el("span", "orbit-row-detail", new Date(item.due).toLocaleString(undefined, {weekday: "short", hour: "2-digit", minute: "2-digit"})));
      box.addEventListener("change", () => orbit.reminders.complete(item.id, box.checked).catch(() => { box.checked = !box.checked; }));
      label.append(box, body);
      return label;
    }
    async function load() {
      try {
        const data = await orbit.data.get({source: "reminders"});
        list.replaceChildren(...(data.items.length ? data.items.map(row)
          : [el("div", "orbit-empty", data.access === "denied" ? "Erlaube Orbit den Zugriff in den Einstellungen." : "Alles erledigt.")]));
      } catch { list.replaceChildren(el("div", "orbit-empty", "Gerade nicht erreichbar.")); }
    }
    load(); orbit.data.subscribe(load);
    document.addEventListener("visibilitychange", () => { if (!document.hidden) load(); });
    </script>

    # Before you finish, check

    - [ ] No logo header, footer, welcome text or viewport tag of your own; content starts at the top.
    - [ ] Semantic HTML and kit classes; page CSS only for the rest, colors only from --orbit-*.
    - [ ] One column at 393 px, the width used when unfolded; nothing scrolls sideways, touch targets 44 px, text 13 px \
    or larger.
    - [ ] Data from orbit.data, then orbit.executor; localStorage only for the app's own entries; nothing invented.
    - [ ] Loading, empty, denied and error states in German; dates and numbers in the device locale.
    - [ ] Every action is a visible button or control; nothing depends on hover or swipe.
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

    /// Words that ask for an app: any word ending in "app" or "apps" ("App", "Wetterapp", "Webapp"), a dashboard,
    /// or one of these.
    static let appWords: Set<String> = ["anwendung", "anwendungen", "application", "programm"]

    static func isAppWord(_ word: String) -> Bool {
        appWords.contains(word) || word.hasSuffix("app") || word.hasSuffix("apps") || word.contains("dashboard")
    }

    static func asksForApp(_ instruction: String) -> Bool {
        words(instruction).contains(where: isAppWord)
    }

    /// A widget, and neither an app nor anything to log, count or tick off (widgets cannot write): "baue mir ein
    /// Widget", "ein Schrittwidget". Anything else stays an app with widgets.
    static func asksForWidgetOnly(_ instruction: String) -> Bool {
        let words = words(instruction)
        let widget = words.contains { $0.contains("widget") }
        return widget && !words.contains(where: isAppWord) && !isInteractive(instruction: instruction, current: nil)
    }

    private static func words(_ instruction: String) -> [String] {
        instruction.lowercased().split { !$0.isLetter }.map(String.init)
    }

    /// A web app for new apps and dashboards; a layout for apps with widgets, apps that write, and edits of a layout
    /// app; only widgets when the request asks for a widget and not an app.
    static func format(instruction: String, current: MiniAppManifest?) -> MiniAppFormat {
        if let current {
            if current.isWidgetOnly { return asksForApp(instruction) ? .layout : .widget }
            return current.isWebApp ? .web : .layout
        }
        if asksForWidgetOnly(instruction) { return .widget }
        let text = instruction.lowercased()
        if text.contains("lock screen") || text.contains("home screen") || text.contains("apple watch") { return .layout }
        let words = text.split { !$0.isLetter }.map(String.init)
        let declarative = words.contains { word in
            layoutWords.contains(word) || layoutStems.contains { word.hasPrefix($0) }
        }
        return declarative ? .layout : .web
    }

    func user(instruction: String, current: MiniAppManifest?, format: MiniAppFormat = .layout) -> String {
        guard let current, let json = try? current.encoded() else {
            return "Create a new \(format == .widget ? "widget" : "app"):\n\(instruction)"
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
    static func handOffRule(format: MiniAppFormat) -> String {
        let bigger = format == .web
            ? "new native iOS features that window.orbit does not offer, or very large apps (many record types, heavy logic)"
            : "several screens or flows, nontrivial logic, external APIs or integrations, games, larger apps that manage records"
        let yours = format == .web
            ? "Apps and dashboards over reminders, calendars, connected services (orbit.executor) or a public API you "
                + "build yourself, also with several screens (list, detail, add form as pushState subpages); iPhone data "
                + "the page cannot reach (location, contacts …) is missing data, not a hand-off."
            : "Simple apps and dashboards that show existing data, such as steps from Health or today's events, you "
                + "build yourself."
        return """
        # Too big for one manifest
        A coding agent (T3 Code) on the owner's server can build bigger apps: \(bigger). If the request is one of \
        those, or you cannot build it well as one manifest, do not write a manifest. Call the hand_off_to_t3_code tool \
        if it is available, otherwise reply with {"handOff": {"reason": "<one short English sentence why>"}}. \(yours)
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
    /// Executor's search while Orbit is connected: a web app's prompt lists the tools that match the request.
    var executorTools: (any ExecutorBrowsing)?
    /// Renders a valid web page once before it is saved; what clearly breaks goes into the repair round.
    var renderProbe: (any PageRendering)?
    var renderProbeTimeout = RenderProbe.timeout

    /// Where a generation is: the model writes, Orbit checks the result.
    enum Step: Sendable, Equatable {
        case writing, validating
    }

    func generate(_ request: MiniAppRequest, progress: @escaping @Sendable (Step) -> Void = { _ in }) async throws -> MiniAppManifest {
        if !webApps, request.current.map({ $0.isWebApp || $0.isWidgetOnly }) == true { throw AIError.webAppOnDevice }
        let format = webApps ? MiniAppPrompt.format(instruction: request.instruction, current: request.current) : .layout
        let interactive = MiniAppPrompt.isInteractive(instruction: request.instruction, current: request.current)
        // A web page is large: one repair round with the validator's issues, not more.
        let maxRepairs = format == .web ? min(maxRepairs, 1) : maxRepairs
        var system = prompt.system(format: format, interactive: interactive)
        if format == .web {
            system += "\n\n" + (await ConnectedTools.section(for: request.instruction, isEdit: request.current != nil,
                                                             browser: executorTools))
        }
        if request.allowsHandOff, format != .widget { system += "\n\n" + MiniAppPrompt.handOffRule(format: format) }
        var conversation = AIConversation(system: system,
                                          turns: [.user(prompt.user(instruction: request.instruction, current: request.current, format: format))],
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
                    if issues.isEmpty, round < maxRepairs, format == .web {
                        designErrors += try await renderFailures(manifest)
                    }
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

    /// The probe's failures; an unavailable or timed-out probe only logs, it never holds up the page.
    private func renderFailures(_ manifest: MiniAppManifest) async throws -> [String] {
        guard let renderProbe else { return [] }
        let log = OrbitLog(source: .app, category: "builds")
        let start = ContinuousClock.now
        do {
            let reports = try await RenderProbe.withTimeout(renderProbeTimeout) { try await renderProbe.render(manifest) }
            let result = RenderProbeResult(reports)
            log.info("\(manifest.id): \(result.logLine(duration: ContinuousClock.now - start))")
            return result.failures
        } catch {
            try Task.checkCancellation()
            log.info("\(manifest.id): Render probe inconclusive: \((error as? RenderProbeUnavailable)?.reason ?? "\(error)")")
            return []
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
            switch format {
            case .web: return ["formatVersion: must be 2; write the app as a web app in web.html"]
            case .widget: return ["formatVersion: must be 2; write only widgets, without web and layout"]
            case .layout: return ["formatVersion: must be 1; write the app as a layout"]
            }
        }
        if format == .web, manifest.web == nil {
            return ["web: required; write the app as a web app in web.html"]
        }
        var issues = MiniAppValidator.issues(in: manifest).map(\.description)
        if format == .widget, manifest.web != nil {
            issues.append("web: a widget has no full-screen app; leave web out")
        }
        if let web = manifest.web {
            issues += webIssues(in: web)
        } else if format == .layout, manifest.widgets.families.isEmpty {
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
