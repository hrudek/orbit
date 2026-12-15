import Foundation

protocol PageRendering: Sendable {
    func render(_ app: MiniAppManifest, files: [String: OrbitPackage.PublicFile]) async throws -> [RenderProbeReport]
}

extension PageRendering {
    func render(_ app: MiniAppManifest) async throws -> [RenderProbeReport] {
        try await render(app, files: [:])
    }
}

struct RenderProbeUnavailable: Error, Equatable {
    var reason: String
}

struct RenderProbeViewport: Sendable {
    var name: String
    var width: Double
    var height: Double
    var theme: WebAppTheme

    var label: String { "\(name) \(Int(width))×\(Int(height))" }

    private static func theme(safeArea: (top: Double, right: Double, bottom: Double, left: Double)) -> WebAppTheme {
        WebAppTheme(dark: false, tint: "rgba(0, 122, 255, 1)", background: "rgba(242, 242, 247, 1)", surface: "rgba(255, 255, 255, 1)",
                    text: "rgba(0, 0, 0, 1)", secondary: "rgba(108, 108, 112, 1)", radius: 16, fontSize: 17, safeArea: safeArea)
    }

    static let phone = RenderProbeViewport(name: "phone", width: 393, height: 852, theme: theme(safeArea: (59, 0, 34, 0)))
    static let duo = RenderProbeViewport(name: "unfolded Duo", width: 1000, height: 700, theme: theme(safeArea: (24, 56, 20, 0)))
}

struct RenderProbeReport: Equatable, Sendable {
    var viewport: String
    var errors: [String] = []
    var blocked: [String] = []
    var blank = false
    var problems: [String] = []
    var waitsOnExecutor = false

    init?(viewport: String, json text: String, waitsOnExecutor: Bool) {
        guard let value = try? JSONValue.decode(Data(text.utf8)) else { return nil }
        func strings(_ key: String) -> [String] {
            (value[key]?.array ?? []).compactMap(\.string).prefix(20).map { String($0.prefix(240)) }
        }
        self.viewport = viewport
        errors = strings("errors")
        blocked = strings("blocked")
        blank = value["blank"]?.bool ?? false
        problems = strings("problems")
        self.waitsOnExecutor = waitsOnExecutor
    }

    init(viewport: String, errors: [String] = [], blocked: [String] = [], blank: Bool = false, problems: [String] = [],
         waitsOnExecutor: Bool = false) {
        self.viewport = viewport
        self.errors = errors
        self.blocked = blocked
        self.blank = blank
        self.problems = problems
        self.waitsOnExecutor = waitsOnExecutor
    }
}

struct RenderProbeResult: Equatable, Sendable {
    var failures: [String] = []
    var warnings: [String] = []

    init(_ reports: [RenderProbeReport]) {
        var seen: Set<String> = []
        func add(_ text: String, _ report: RenderProbeReport, failure: Bool) {
            guard seen.insert(text).inserted else { return }
            let line = "web.html (rendered on the \(report.viewport)): \(text)"
            if failure { failures.append(line) } else { warnings.append(line) }
        }
        for report in reports {
            let complete = report.blocked.isEmpty
            for error in report.errors {
                add("the page throws \(error)", report, failure: complete)
            }
            if report.blank {
                add("the page shows nothing after loading; render content or an empty state", report,
                    failure: complete && !report.waitsOnExecutor)
            }
            for problem in report.problems {
                if problem.hasPrefix("scrolls sideways") {
                    add(problem + "; make every element fit the screen width", report, failure: true)
                } else if problem.hasPrefix("text at ") {
                    guard let size = Double(problem.dropFirst(8).prefix { $0.isNumber || $0 == "." }), size < MiniAppDesign.minTextPx else { continue }
                    add(problem.replacingOccurrences(of: " (at least 13)", with: ""), report, failure: false)
                } else {
                    add(problem, report, failure: false)
                }
            }
            if !complete {
                add("blocked loads (the check runs offline): " + report.blocked.prefix(3).joined(separator: ", "), report, failure: false)
            }
        }
    }

    func logLine(duration: Duration) -> String {
        let verdict = failures.isEmpty ? "passed" : "\(failures.count) failure(s)"
        let details = (failures + warnings.prefix(6)).map { "\n- \($0)" }.joined()
        let milliseconds = duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
        return "Render probe: \(verdict), \(warnings.count) warning(s) in \(milliseconds) ms\(details)"
    }
}

enum RenderProbe {
    static let settle: Duration = .milliseconds(800)
    static let timeout: Duration = .seconds(6)

    static let contentSecurityPolicy = [
        "default-src 'self' data: blob:", "script-src 'self' 'unsafe-inline' 'unsafe-eval' data: blob:",
        "style-src 'self' 'unsafe-inline' data: blob:", "connect-src 'self'", "frame-src data: blob: about:",
    ].joined(separator: "; ")

    static let head = #"<meta http-equiv="Content-Security-Policy" content="\#(contentSecurityPolicy)">"#

    static let contentRules = #"""
    [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},\#
    {"trigger":{"url-filter":"^(orbit-app|data|blob|about):"},"action":{"type":"ignore-previous-rules"}}]
    """#

    static let collectorScript = #"""
    (() => {
      const errors = [], blocked = [];
      const text = (value) => value && value.message ? `${value.name || "Error"}: ${value.message}` : String(value);
      window.addEventListener("error", (event) => {
        errors.push((event.error ? text(event.error) : event.message || "Error") + (event.lineno ? ` (line ${event.lineno})` : ""));
      });
      window.addEventListener("unhandledrejection", (event) => errors.push("an unhandled rejection: " + text(event.reason)));
      document.addEventListener("securitypolicyviolation", (event) => blocked.push(event.blockedURI || event.violatedDirective));
      Object.defineProperty(window, "__orbitProbe", { value: () => ({ errors: errors.slice(0, 20), blocked: [...new Set(blocked)] }) });
    })();
    """#

    static let inspect = #"""
    () => {
      const problems = [], root = document.documentElement;
      const shown = (el) => { const r = el.getBoundingClientRect(); return el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && !el.closest("details:not([open]) > :not(summary)") && r.width > 1 && r.height > 1; };
      const inline = (el) => el.tagName === "A" && [...el.parentElement.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim());
      const name = (el) => el.tagName.toLowerCase() + (el.id ? "#" + el.id : "") + (el.className && typeof el.className === "string" ? "." + el.className.trim().split(/\s+/).join(".") : "") + ` "${(el.textContent || el.getAttribute("aria-label") || "").trim().slice(0, 30)}"`;
      if (root.scrollWidth > root.clientWidth + 1) problems.push(`scrolls sideways: ${root.scrollWidth} px wide in a ${root.clientWidth} px viewport`);
      const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let node; (node = walker.nextNode());) {
        const el = node.parentElement;
        if (!el || !node.textContent.trim() || el.closest("svg,script,style,[aria-hidden=true]") || !shown(el)) continue;
        const size = parseFloat(getComputedStyle(el).fontSize);
        if (size < 13) problems.push(`text at ${size} px (at least 13): ${name(el)}`);
      }
      const controls = "a[href],button,input:not([type=hidden]),select,textarea,summary,[role=button],[role=switch],[role=tab],[onclick]";
      for (const el of document.querySelectorAll(controls)) {
        if (inline(el)) continue;
        const areas = [el, ...(el.labels ?? []), el.closest("label")].filter((x) => x && shown(x)).map((x) => x.getBoundingClientRect());
        if (!areas.length) continue;
        const width = Math.max(...areas.map((r) => r.width)), height = Math.max(...areas.map((r) => r.height));
        if (width < 43.5 || height < 43.5) problems.push(`touch target ${Math.round(width)}×${Math.round(height)} px (at least 44×44): ${name(el)}`);
      }
      return [...new Set(problems)];
    }
    """#

    static let inspectCall = """
    const blank = document.body.innerText.trim().length === 0 && !document.querySelector("canvas,svg,img");
    return JSON.stringify({ ...window.__orbitProbe(), blank, problems: (\(inspect))() });
    """

    static func withTimeout<Value: Sendable>(_ timeout: Duration, _ body: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask(operation: body)
            group.addTask {
                try await Task.sleep(for: timeout)
                throw RenderProbeUnavailable(reason: "timed out after \(timeout)")
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}

struct ProbeWebSystem: WebSystem {
    private static let day = Date(timeIntervalSince1970: 0)

    func reminders(includeCompleted: Bool, list: String?) async throws -> [WebReminder] { [] }
    func reminderLists() async throws -> [WebList] { [] }
    func reminder(id: String) async throws -> WebReminder { reminder(id, WebReminderChange()) }
    func createReminder(_ change: WebReminderChange) async throws -> WebReminder { reminder("probe-reminder", change) }
    func updateReminder(id: String, _ change: WebReminderChange) async throws -> WebReminder { reminder(id, change) }
    func deleteReminder(id: String) async throws {}

    func events(from: Date, to: Date, calendar: String?) async throws -> [WebEvent] { [] }
    func calendars() async throws -> [WebList] { [] }
    func event(id: String) async throws -> WebEvent { event(id, WebEventChange()) }
    func createEvent(_ change: WebEventChange) async throws -> WebEvent { event("probe-event|0", change) }
    func updateEvent(id: String, _ change: WebEventChange) async throws -> WebEvent { event(id, change) }
    func deleteEvent(id: String) async throws {}

    private func reminder(_ id: String, _ change: WebReminderChange) -> WebReminder {
        WebReminder(id: id, title: change.title ?? "", notes: nil, due: nil, priority: change.priority ?? 0,
                    list: change.list ?? "Reminders", color: nil, completed: change.completed ?? false, completedAt: nil)
    }

    private func event(_ id: String, _ change: WebEventChange) -> WebEvent {
        let start = change.start ?? Self.day
        return WebEvent(id: id, title: change.title ?? "", start: start, end: change.end ?? start, allDay: change.allDay ?? false,
                        location: nil, notes: nil, calendar: change.calendar ?? "Calendar", color: nil, recurring: false)
    }
}
