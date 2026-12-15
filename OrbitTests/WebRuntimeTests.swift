import Foundation
import Testing

/// Reminders and events in memory, as EventKit would hand them over.
actor FakeWebSystem: WebSystem {
    var reminders: [WebReminder]
    var events: [WebEvent]
    var access = true
    var deleted: [String] = []

    init(reminders: [WebReminder] = [], events: [WebEvent] = []) {
        self.reminders = reminders
        self.events = events
    }

    func deny() { access = false }

    private func check() throws { if !access { throw WebBridgeError(.permissionDenied, "no access") } }

    func reminders(includeCompleted: Bool, list: String?) throws -> [WebReminder] {
        try check()
        return reminders.filter { (includeCompleted || !$0.completed) && (list == nil || $0.list == list) }
    }

    func reminderLists() throws -> [WebList] {
        try check()
        return [WebList(title: "Home", color: "#FF9500", isDefault: true)]
    }

    func reminder(id: String) throws -> WebReminder {
        try check()
        guard let match = reminders.first(where: { $0.id == id }) else { throw WebBridgeError(.notFound, "no reminder with that id") }
        return match
    }

    func createReminder(_ change: WebReminderChange) throws -> WebReminder {
        try check()
        var reminder = WebReminder(id: "r\(reminders.count + 1)", title: "", priority: 0, list: "Home", completed: false)
        apply(change, to: &reminder)
        reminders.append(reminder)
        return reminder
    }

    func updateReminder(id: String, _ change: WebReminderChange) throws -> WebReminder {
        var reminder = try reminder(id: id)
        apply(change, to: &reminder)
        reminders = reminders.map { $0.id == id ? reminder : $0 }
        return reminder
    }

    private func apply(_ change: WebReminderChange, to reminder: inout WebReminder) {
        if let title = change.title { reminder.title = title }
        if case .set(let due) = change.due { reminder.due = due } else if change.due == .clear { reminder.due = nil }
        if case .set(let notes) = change.notes { reminder.notes = notes } else if change.notes == .clear { reminder.notes = nil }
        if let completed = change.completed { reminder.completed = completed }
        if let priority = change.priority { reminder.priority = priority }
        if let list = change.list { reminder.list = list }
    }

    func deleteReminder(id: String) throws {
        _ = try reminder(id: id)
        reminders.removeAll { $0.id == id }
        deleted.append(id)
    }

    func events(from: Date, to: Date, calendar: String?) throws -> [WebEvent] {
        try check()
        return events.filter { $0.start < to && $0.end > from && (calendar == nil || $0.calendar == calendar) }
    }

    func calendars() throws -> [WebList] {
        try check()
        return [WebList(title: "Work", color: "#3366FF", isDefault: true)]
    }

    func event(id: String) throws -> WebEvent {
        try check()
        guard let match = events.first(where: { $0.id == id }) else { throw WebBridgeError(.notFound, "no event with that id") }
        return match
    }

    func createEvent(_ change: WebEventChange) throws -> WebEvent {
        try check()
        let start = change.start ?? .now
        let event = WebEvent(id: "e\(events.count + 1)", title: change.title ?? "", start: start, end: change.end ?? start.addingTimeInterval(3600),
                             allDay: change.allDay ?? false, calendar: change.calendar ?? "Work", recurring: false)
        events.append(event)
        return event
    }

    func updateEvent(id: String, _ change: WebEventChange) throws -> WebEvent {
        var event = try event(id: id)
        if let title = change.title { event.title = title }
        events = events.map { $0.id == id ? event : $0 }
        return event
    }

    func deleteEvent(id: String) throws {
        _ = try event(id: id)
        events.removeAll { $0.id == id }
        deleted.append(id)
    }
}

final class Clock: @unchecked Sendable {
    var now = Fixtures.date("2026-12-14T09:00:00Z")
}

/// What a page's delete calls asked, and the answer to give.
@MainActor
final class Answers {
    var questions: [WebConfirmation] = []
    var answer = true
}

@MainActor
struct WebRuntimeTests {
    static func agenda() throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/agenda.miniapp.json")))
    }

    static func message(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    static let now = Fixtures.date("2026-12-14T09:00:00Z")

    static var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return calendar
    }

    static func system() -> FakeWebSystem {
        FakeWebSystem(
            reminders: [
                WebReminder(id: "a", title: "Call Mo", due: WebDue(date: Fixtures.date("2026-12-14T15:00:00Z"), hasTime: true),
                            priority: 1, list: "Home", completed: false),
                WebReminder(id: "b", title: "Taxes", priority: 0, list: "Home", completed: false),
                WebReminder(id: "c", title: "Milk", due: WebDue(date: Fixtures.date("2026-12-12T23:00:00Z"), hasTime: false),
                            priority: 0, list: "Home", completed: false),
                WebReminder(id: "d", title: "Done", priority: 0, list: "Home", completed: true),
            ],
            events: [
                WebEvent(id: "x|1", title: "Standup", start: Fixtures.date("2026-12-14T10:00:00Z"), end: Fixtures.date("2026-12-14T10:15:00Z"),
                         allDay: false, calendar: "Work", color: "#3366FF", recurring: true),
                WebEvent(id: "y|2", title: "Trip", start: Fixtures.date("2026-12-20T08:00:00Z"), end: Fixtures.date("2026-12-20T12:00:00Z"),
                         allDay: false, location: "Bahnhof", calendar: "Work", recurring: false),
            ])
    }

    static func bridge(_ system: FakeWebSystem, confirm: @escaping @MainActor (WebConfirmation) async -> Bool = { _ in true }) throws -> WebBridge {
        let bridge = WebBridge(app: try agenda(), system: system, calendar: berlin, confirm: confirm)
        bridge.now = { now }
        return bridge
    }

    static func reply(_ bridge: WebBridge, _ method: String, _ params: [String: Any]) async -> Result<JSONValue, WebBridgeError> {
        switch await bridge.handle(message(["method": method, "params": params])) {
        case .success(.reply(let value)): .success(value)
        case .success(.close), .success(.haptic): .success(.null)
        case .failure(let error): .failure(error)
        }
    }

    @Test func agendaSampleIsAValidWebApp() throws {
        let app = try Self.agenda()
        #expect(app.isWebApp)
        #expect(MiniAppValidator.issues(in: app) == [])
        #expect(app.web?.html.contains("orbit.reminders.complete") == true)
    }

    @Test func callsAreCheckedBeforeAnythingRuns() {
        let zone = Fixtures.berlin
        #expect(WebBridgeCall.parse(Self.message(["method": "data.get", "params": ["source": "calendar"]]), timeZone: zone)
            == .success(.calendar(from: nil, to: nil, calendar: nil)))
        #expect(WebBridgeCall.parse(Self.message(["method": "data.get", "params": ["source": "reminders", "includeCompleted": true]]), timeZone: zone)
            == .success(.reminders(includeCompleted: true, list: nil)))
        #expect(WebBridgeCall.parse(Self.message(["method": "close", "params": [:]]), timeZone: zone) == .success(.close))
        #expect(WebBridgeCall.parse(Self.message(["method": "data.get", "params": [
            "source": "health", "keys": ["health.steps.today", "health.sleep.asleep", "health.heartRate.latest", "health.steps.today"],
        ]]), timeZone: zone) == .success(.health(keys: ["health.steps.today", "health.sleep.asleep", "health.heartRate.latest"])))
        #expect(WebBridgeCall.parse(Self.message(["method": "health.requestAccess", "params": [:]]), timeZone: zone)
            == .success(.requestHealthAccess))
        #expect(WebBridgeCall.parse(Self.message(["method": "reminders.update", "params": ["id": "a", "patch": ["completed": true, "due": NSNull()]]]),
                                    timeZone: zone) == .success(.updateReminder(id: "a", WebReminderChange(due: .clear, completed: true))))
        let day = WebDue(date: Fixtures.date("2026-12-14T23:00:00Z"), hasTime: false)
        #expect(WebBridgeCall.parse(Self.message(["method": "reminders.create", "params": ["title": "Milk", "due": "2026-12-15"]]), timeZone: zone)
            == .success(.createReminder(WebReminderChange(title: "Milk", due: .set(day)))))
        #expect(WebBridgeCall.parse(Self.message(["method": "calendar.create", "params": ["title": "Lunch", "start": "2026-12-14T11:00:00.000Z"]]),
                                    timeZone: zone)
            == .success(.createEvent(WebEventChange(title: "Lunch", start: Fixtures.date("2026-12-14T11:00:00Z"), allDay: false))))
        let failures: [(Any?, WebBridgeError.Code)] = [
            (["method": "data.get"], .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "health"]]), .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "health", "keys": []]]), .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "health", "keys": ["calendar.today.count"]]]), .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "health", "keys": ["health.steps.tomorrow"]]]), .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "health", "keys": Array(repeating: "health.steps.today", count: 25)]]),
             .invalidParams),
            (Self.message(["method": "health.requestAccess", "params": ["types": ["steps"]]]), .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "calendar", "range": "year"]]), .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "calendar", "from": "tomorrow"]]), .invalidParams),
            (Self.message(["method": "data.get"]), .invalidParams),
            (Self.message(["method": "reminders.create", "params": ["due": "2026-12-15"]]), .invalidParams),
            (Self.message(["method": "reminders.create", "params": ["title": "x", "priority": 12]]), .invalidParams),
            (Self.message(["method": "reminders.update", "params": ["id": "a"]]), .invalidParams),
            (Self.message(["method": "reminders.delete", "params": [:]]), .invalidParams),
            (Self.message(["method": "calendar.create", "params": ["title": "x"]]), .invalidParams),
            (Self.message(["method": "calendar.create", "params": ["title": "x", "start": "2026-12-15T10:00:00Z", "end": "2026-12-15T09:00:00Z"]]),
             .invalidParams),
            (Self.message(["method": "actions.run", "params": [:]]), .notFound),
            ("not json", .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": String(repeating: "x", count: 17_000)]]), .invalidParams),
        ]
        for (body, code) in failures {
            guard case .failure(let error) = WebBridgeCall.parse(body, timeZone: zone) else {
                Issue.record("accepted \(String(describing: body))")
                continue
            }
            #expect(error.code == code)
        }
    }

    @Test func healthReadsOrbitsValuesAndAsksThroughOrbit() async throws {
        let bridge = try Self.bridge(Self.system())
        let health = FakeWebHealth()
        health.points = [
            "health.steps.today": DataPoint(.number(6_843), updatedAt: Self.now),
            "health.sleep.bedtime": DataPoint(.date(Fixtures.date("2026-12-13T22:30:00Z")), updatedAt: Self.now),
        ]
        bridge.health = { health }
        let keys = ["health.steps.today", "health.sleep.bedtime", "health.bodyMass.latest"]
        let reply = try await Self.reply(bridge, "data.get", ["source": "health", "keys": keys]).get()
        #expect(health.reads == [Set(keys)])
        #expect(reply["access"] == "notRequested")
        let values = try #require(reply["values"]?.object)
        #expect(values["health.steps.today"]?["value"] == .double(6_843))
        #expect(values["health.steps.today"]?["updatedAt"] == "2026-12-14T10:00:00+01:00")
        #expect(values["health.steps.today"]?["text"]?.string?.isEmpty == false)
        #expect(values["health.sleep.bedtime"]?["value"] == "2026-12-13T23:30:00+01:00")
        #expect(values["health.bodyMass.latest"] == .null)

        let asked = try await Self.reply(bridge, "health.requestAccess", [:]).get()
        #expect(health.requests == 1)
        #expect(asked["access"] == "requested")
    }

    @Test func aHealthValueGoneFromTheLatestReadIsNullNotStale() async throws {
        var snapshot = DataSnapshot(points: [
            "health.steps.today": DataPoint(.number(6_843), updatedAt: Self.now),
            "health.bodyMass.latest": DataPoint(.number(72.5), updatedAt: Self.now),
            "health.heartRate.latest": DataPoint(.number(64), updatedAt: Self.now),
        ])
        let covered: Set = ["health.bodyMass.latest", "health.heartRate.latest"]
        let changed = snapshot.replace(covered, with: ["health.heartRate.latest": DataPoint(.number(64), updatedAt: Self.now)])
        #expect(changed == ["health.bodyMass.latest"])
        #expect(snapshot.points["health.steps.today"] != nil)
        #expect(snapshot.replace(covered, with: ["health.heartRate.latest": DataPoint(.number(64), updatedAt: Self.now)]).isEmpty)

        let bridge = try Self.bridge(Self.system())
        let health = FakeWebHealth()
        health.points = snapshot.points
        bridge.health = { health }
        let reply = try await Self.reply(bridge, "data.get", ["source": "health", "keys": ["health.bodyMass.latest", "health.heartRate.latest"]]).get()
        #expect(reply["values"]?["health.bodyMass.latest"] == .null)
        #expect(reply["values"]?["health.heartRate.latest"]?["value"] == .double(64))
    }

    @Test func aFailedHealthQueryKeepsItsValueAnEmptyOneClearsIt() {
        let old = DataPoint(.number(1), updatedAt: Self.now)
        var snapshot = DataSnapshot(points: ["health.bodyMass.latest": old, "health.heartRate.latest": old, "health.restingHeartRate.latest": old])
        let keys: Set = ["health.bodyMass.latest", "health.heartRate.latest", "health.restingHeartRate.latest"]
        let read = FakeHealthReader(failing: ["health.bodyMass.latest"], values: ["health.restingHeartRate.latest": 52]).read(keys)
        let changed = snapshot.replace(read.answered(keys), with: read.points)
        #expect(snapshot.points["health.bodyMass.latest"] == old)
        #expect(snapshot.points["health.heartRate.latest"] == nil)
        #expect(snapshot.points["health.restingHeartRate.latest"]?.value == .number(52))
        #expect(changed == ["health.heartRate.latest", "health.restingHeartRate.latest"])
    }

    @Test func healthWithoutHealthKitIsUnavailableNotAnError() async throws {
        let bridge = try Self.bridge(Self.system())
        let reply = try await Self.reply(bridge, "data.get", ["source": "health", "keys": ["health.steps.today"]]).get()
        #expect(reply["access"] == "unavailable")
        #expect(reply["values"]?["health.steps.today"] == .null)
        #expect(try await Self.reply(bridge, "health.requestAccess", [:]).get()["access"] == "unavailable")
    }

    @Test func remindersComeWhole() async throws {
        let bridge = try Self.bridge(Self.system())
        let value = try await Self.reply(bridge, "data.get", ["source": "reminders"]).get()
        #expect(value["access"] == .string("granted"))
        #expect(value["counts"] == .object(["open": .double(3), "today": .double(2), "overdue": .double(1)]))
        #expect(value["items"]?.array?.compactMap { $0["id"]?.string } == ["c", "a", "b"])
        #expect(value["items"]?.array?[1] == .object([
            "id": .string("a"), "title": .string("Call Mo"), "notes": .null, "due": .string("2026-12-14T16:00:00+01:00"),
            "dueHasTime": .bool(true), "priority": .int(1), "list": .string("Home"), "color": .null, "completed": .bool(false),
            "completedAt": .null,
        ]))
        #expect(value["lists"] == .array([.object(["title": .string("Home"), "color": .string("#FF9500"), "default": .bool(true)])]))
        let all = try await Self.reply(bridge, "data.get", ["source": "reminders", "includeCompleted": true]).get()
        #expect(all["items"]?.array?.last?["id"] == .string("d"))
        #expect(all["counts"]?["open"] == .double(3))
    }

    @Test func calendarReadsARange() async throws {
        let bridge = try Self.bridge(Self.system())
        let week = try await Self.reply(bridge, "data.get", ["source": "calendar"]).get()
        #expect(week["today"] == .object(["count": .double(1), "remaining": .double(1)]))
        #expect(week["freeUntil"] == .string("2026-12-14T11:00:00+01:00"))
        #expect(week["busyUntil"] == .null)
        #expect(week["events"]?.array?.compactMap { $0["id"]?.string } == ["x|1", "y|2"])
        #expect(week["events"]?.array?.first?["recurring"] == .bool(true))
        let today = try await Self.reply(bridge, "data.get", ["source": "calendar", "from": "2026-12-14", "to": "2026-12-15"]).get()
        #expect(today["events"]?.array?.compactMap { $0["title"]?.string } == ["Standup"])
        #expect(today["calendars"]?.array?.count == 1)
        guard case .failure(let error) = await Self.reply(bridge, "data.get", ["source": "calendar", "from": "2026-12-15", "to": "2026-12-14"]) else {
            Issue.record("accepted an empty range")
            return
        }
        #expect(error.code == .invalidParams)
    }

    @Test func withoutAccessReadsAreEmptyAndWritesReject() async throws {
        let system = Self.system()
        await system.deny()
        let bridge = try Self.bridge(system)
        let value = try await Self.reply(bridge, "data.get", ["source": "reminders"]).get()
        #expect(value["access"] == .string("denied"))
        #expect(value["counts"]?["open"] == .null)
        #expect(value["items"] == .array([]))
        guard case .failure(let error) = await Self.reply(bridge, "reminders.create", ["title": "x"]) else {
            Issue.record("wrote without access")
            return
        }
        #expect(error.code == .permissionDenied)
    }

    @Test func writesRunAtOnce() async throws {
        let system = Self.system()
        let answers = Answers()
        let bridge = try Self.bridge(system) { answers.questions.append($0); return true }
        let done = try await Self.reply(bridge, "reminders.update", ["id": "a", "patch": ["completed": true]]).get()
        #expect(done["completed"] == .bool(true))
        let created = try await Self.reply(bridge, "reminders.create", ["title": "Brot", "due": "2026-12-15", "priority": 5]).get()
        #expect(created["title"] == .string("Brot"))
        #expect(created["due"] == .string("2026-12-15T00:00:00+01:00"))
        #expect(created["dueHasTime"] == .bool(false))
        let event = try await Self.reply(bridge, "calendar.create", ["title": "Lunch", "start": "2026-12-14T12:00:00+01:00"]).get()
        #expect(event["end"] == .string("2026-12-14T13:00:00+01:00"))
        #expect(answers.questions.isEmpty)
        guard case .failure(let error) = await Self.reply(bridge, "reminders.update", ["id": "nope", "patch": ["title": "x"]]) else {
            Issue.record("updated a missing reminder")
            return
        }
        #expect(error.code == .notFound)
    }

    @Test func deletesAskFirst() async throws {
        let system = Self.system()
        let answers = Answers()
        answers.answer = false
        let bridge = try Self.bridge(system) { answers.questions.append($0); return answers.answer }
        guard case .failure(let error) = await Self.reply(bridge, "reminders.delete", ["id": "a"]) else {
            Issue.record("deleted without a yes")
            return
        }
        #expect(error.code == .cancelled)
        #expect(answers.questions == [WebConfirmation(message: "“Call Mo” will be deleted.", action: "Delete")])
        #expect(await system.deleted == [])
        answers.answer = true
        let deleted = try await Self.reply(bridge, "calendar.delete", ["id": "y|2"]).get()
        #expect(deleted == .object(["deleted": .bool(true), "id": .string("y|2")]))
        #expect(answers.questions.last?.message == "“Trip” will be deleted from the calendar.")
        #expect(await system.deleted == ["y|2"])
        #expect(WebConfirmation.question == "Do you really want to do this?")
    }

    @Test func callsAreRateLimited() async throws {
        let bridge = try Self.bridge(Self.system())
        let clock = Clock()
        bridge.now = { clock.now }
        for _ in 0..<60 {
            guard case .success = await Self.reply(bridge, "close", [:]) else {
                Issue.record("limited too early")
                return
            }
        }
        guard case .failure(let error) = await Self.reply(bridge, "close", [:]) else {
            Issue.record("not limited")
            return
        }
        #expect(error.code == .rateLimited)
        clock.now = clock.now.addingTimeInterval(10)
        guard case .success = await Self.reply(bridge, "close", [:]) else {
            Issue.record("still limited after the window")
            return
        }
    }

    @Test func policyComesBeforeThePagesMarkup() {
        let page = MiniAppWeb(html: "  <!DOCTYPE html><html><head><script>1</script></head><body></body></html>")
        let prepared = WebAppDocument.prepare(page)
        #expect(prepared.hasPrefix("  <!DOCTYPE html><meta http-equiv=\"Content-Security-Policy\""))
        #expect(prepared.contains("connect-src 'self' https: wss:"))
        #expect(prepared.contains("script-src 'self' https: 'unsafe-inline'"))
        #expect(!prepared.contains("'none'"))
        #expect(prepared.contains("id=\"orbit-base\""))
        let bare = WebAppDocument.prepare(MiniAppWeb(html: "<html><body>x</body></html>", baseStyle: false))
        #expect(bare.hasPrefix("<!DOCTYPE html><meta http-equiv=\"Content-Security-Policy\""))
        #expect(!bare.contains("orbit-base"))
        #expect(bare.contains("orbit-system"))
    }

    @Test func everyPageGetsTheNativeRulesAndTheKit() {
        for page in [MiniAppWeb(html: "<html><head><meta name=\"viewport\" content=\"width=device-width\"></head><body></body></html>"),
                     MiniAppWeb(html: "<html><body>x</body></html>", baseStyle: false)] {
            let prepared = WebAppDocument.prepare(page)
            #expect(prepared.contains("<meta name=\"viewport\" content=\"\(WebAppDocument.viewport)\">"))
            #expect(prepared.contains("id=\"orbit-kit\""))
            #expect(prepared.contains("id=\"orbit-system\""))
        }
        for rule in ["maximum-scale=1", "user-scalable=no", "viewport-fit=cover", "initial-scale=1"] {
            #expect(WebAppDocument.viewport.contains(rule), "\(rule)")
        }
        let system = WebAppDocument.systemStyle
        for rule in ["-webkit-text-size-adjust:100%!important", "-webkit-tap-highlight-color:transparent!important",
                     "-webkit-touch-callout:none!important", "user-select:none!important", "touch-action:manipulation",
                     "input,textarea,select,[contenteditable]", "user-select:text!important"] {
            #expect(system.contains(rule), "\(rule)")
        }
        let script = WebAppDocument.nativeScript
        #expect(script.contains("\"\(WebAppDocument.viewport)\""))
        #expect(script.contains("MutationObserver") && script.contains("gesturestart"))
        for name in ["orbit-list", "orbit-row", "orbit-card", "orbit-button", "orbit-button.secondary", "orbit-button.destructive",
                     "orbit-input", "orbit-checkbox", "orbit-checkbox:checked", "orbit-section-header", "orbit-empty", "orbit-safe",
                     "min-height:44px", "box-sizing:border-box", "-apple-system", "light-dark("] {
            #expect(WebAppDocument.kitCSS.contains(name), "\(name)")
        }
        for css in [WebAppDocument.kitCSS, WebAppDocument.baseCSS, WebAppDocument.systemStyle] {
            #expect(!css.contains("`") && !css.contains("${") && !css.contains("\\"))
        }
    }

    /// Plain semantic HTML looks native without classes; zero specificity, so page rules win, and pages that opt
    /// out of the base style keep only the kit.
    @Test func plainElementsGetNativeDefaults() {
        let base = WebAppDocument.baseCSS
        for rule in [":where(h1){", ":where(h2){", ">:where(ul:not([class]),ol:not([class])){", ">:where(li){min-height:44px",
                     ":where(button){padding:11px 14px",
                     ":where(button:active){opacity:.6}", "[type=checkbox],[type=radio],[type=range]", "select,textarea){",
                     "::-webkit-date-and-time-value", ":where(input[type=range])", ":where(textarea){", ":where(progress)",
                     "::-webkit-progress-value{background:var(--orbit-tint)", ":where(details:not([class])>summary:not([class]))",
                     ":where(dialog){", ":where(dialog)::backdrop", "accent-color:var(--orbit-tint)", ":where(:focus-visible)"] {
            #expect(base.contains(rule), "\(rule)")
        }
        for selector in Self.selectors(base) {
            #expect(Self.specificityOutsideWhere(selector).isEmpty, "\(selector)")
        }
        let page = WebAppDocument.prepare(MiniAppWeb(html: "<html><body><h1>x</h1></body></html>", baseStyle: false))
        #expect(!page.contains("id=\"orbit-base\"") && !page.contains(":where(h1)"))
        #expect(WebAppDocument.prepare(MiniAppWeb(html: "<h1>x</h1>")).contains(WebAppDocument.baseStyle))
    }

    /// The defaults stay out of the way of pages that style their own elements.
    @Test func plainDefaultsLeaveStyledElementsAlone() {
        let base = WebAppDocument.baseCSS
        let rules = base.split(separator: "}").map(String.init)
        func declarations(of selector: String) -> [String] {
            rules.filter { $0.hasPrefix(selector + "{") }.map { String($0.dropFirst(selector.count + 1)) }
        }
        // Size attributes on images win: only images without a height get an automatic one.
        #expect(declarations(of: ":where(img,video)") == ["max-width:100%"])
        #expect(declarations(of: ":where(img:not([height]),video:not([height]))") == ["height:auto"])
        // Lists, rows and details only take the grouped look without a class of their own.
        for rule in rules where rule.contains("ul") || rule.contains("ol)") || rule.contains("details") {
            #expect(rule.contains(":not([class])"), "\(rule)")
        }
        #expect(!base.contains("space-between"))
        // A page's own height wins: buttons, fields, textareas and sliders never get a minimum height.
        for rule in rules where rule.hasPrefix(":where(button){") || rule.contains("select,textarea){-webkit-appearance:none")
            || rule.hasPrefix(":where(select){") || rule.hasPrefix(":where(textarea){")
            || rule.hasPrefix(":where(input[type=range]){") {
            #expect(!rule.contains("min-height") && !rule.contains(";height"), "\(rule)")
        }
        // Their padding alone makes a 44 pt target: 17 px text at the kit's 1.3 line height plus both paddings.
        #expect(WebAppDocument.kitCSS.contains("line-height:1.3}"))
        for rule in rules where rule.hasPrefix(":where(button){") || rule.contains("select,textarea){-webkit-appearance:none") {
            let padding = rule.components(separatedBy: "padding:").dropFirst().first?.prefix { $0.isNumber } ?? ""
            #expect(17 * 1.3 + 2 * (Double(padding) ?? 0) >= 44, "\(rule)")
        }
        // A page's own summary marker stays the only one: the native marker is only tinted, never replaced.
        let summary = rules.filter { $0.contains("summary") }
        #expect(!summary.isEmpty && summary.allSatisfy { !$0.contains("::after") && !$0.contains("display:") && !$0.contains("list-style") })
        // `hidden` keeps hiding whatever display a default gives an element; last, so it beats base and kit rules.
        let hidden = ":where([hidden]:not([hidden=until-found])){display:none}"
        #expect(WebAppDocument.kitCSS.hasSuffix(hidden))
        let prepared = WebAppDocument.prepare(MiniAppWeb(html: "<textarea hidden></textarea>"))
        #expect(prepared.range(of: hidden)!.lowerBound > prepared.range(of: ":where(textarea){")!.lowerBound)
        // Fields are full width only as a direct child of a block container, never in a label or with a size.
        let field = rules.first { $0.contains("select,textarea){-webkit-appearance:none") } ?? ""
        #expect(!field.isEmpty && !field.contains("display:block") && !field.contains(";width:100%"))
        let fullWidth = rules.filter { $0.hasSuffix("{display:block;width:100%") }
        #expect(fullWidth.count == 1)
        #expect(fullWidth.allSatisfy { $0.contains("input:not([size],") && $0.contains("textarea:not([cols])") && !$0.contains("label") })
        // A field followed by its button (`<form><input> <button>Add</button></form>`) keeps sharing the row.
        #expect(fullWidth.allSatisfy { $0.contains(":not(:has(+button,+input[type=submit],+input[type=button]))") })
        #expect(base.contains(">:where(input,select,textarea)+:where(input,select,textarea){margin-top:12px}"))
        // Only text-like fields in a card take the page background, not buttons, colors or files.
        let card = rules.first { $0.hasPrefix(":where(.orbit-card) :where(input") } ?? ""
        for type in ["checkbox", "radio", "range", "color", "file", "hidden", "button", "submit", "reset", "image"] {
            #expect(card.contains("[type=\(type)]"), "\(type)")
        }
        #expect(WebAppDocument.kitCSS.contains(":where(.orbit-card .orbit-input){background:var(--orbit-bg)}"))
    }

    /// The selectors of every style rule in `css`, also inside @media and @container, without keyframe steps.
    static func selectors(_ css: String) -> [String] {
        var selectors: [String] = []
        var prelude = "", depth = 0, keyframes = -1
        for character in css {
            switch character {
            case "{":
                let head = prelude.trimmingCharacters(in: .whitespaces)
                if head.hasPrefix("@keyframes") { keyframes = depth }
                else if !head.hasPrefix("@"), keyframes < 0 { selectors.append(head) }
                depth += 1
                prelude = ""
            case "}":
                depth -= 1
                if depth == keyframes { keyframes = -1 }
                prelude = ""
            case ";":
                prelude = ""
            default:
                prelude.append(character)
            }
        }
        return selectors
    }

    /// The `:where(…)` groups of a selector, with balanced parentheses.
    static func whereGroups(_ selector: String) -> [String] {
        var groups: [String] = []
        var rest = Substring(selector)
        while let start = rest.range(of: ":where(") {
            var depth = 1, index = start.upperBound
            while depth > 0, index < rest.endIndex {
                if rest[index] == "(" { depth += 1 } else if rest[index] == ")" { depth -= 1 }
                index = rest.index(after: index)
            }
            groups.append(String(rest[start.lowerBound..<index]))
            rest = rest[index...]
        }
        return groups
    }

    /// What adds specificity outside `:where(…)`: anything left but combinators and one trailing pseudo-element.
    static func specificityOutsideWhere(_ selector: String) -> String {
        var rest = selector
        for group in whereGroups(selector) { rest = rest.replacingOccurrences(of: group, with: " ") }
        return rest.split(separator: ",").map { part -> String in
            var part = String(part)
            if let pseudo = part.range(of: "::", options: .backwards),
               part[pseudo.upperBound...].allSatisfy({ $0.isLetter || $0 == "-" }) {
                part.removeSubrange(pseudo.lowerBound...)
            }
            return part.filter { !" >+~".contains($0) }
        }.joined()
    }

    @Test func zeroSpecificityCheckFindsLeaks() {
        #expect(Self.specificityOutsideWhere(":where(input):focus-visible") == ":focus-visible")
        #expect(Self.specificityOutsideWhere(":where(.a) .b") == ".b")
        #expect(Self.specificityOutsideWhere(":where(.a)>:where(li+li)").isEmpty)
        #expect(Self.specificityOutsideWhere(":where(dialog)::backdrop").isEmpty)
        #expect(Self.specificityOutsideWhere(":where(*),:where(*)::before,:where(*)::after").isEmpty)
        #expect(Self.selectors("@media (x){:where(a){b:c}}@keyframes k{from{o:1}to{o:0}}:where(d){e:f}") == [":where(a)", ":where(d)"])
    }

    @Test func kitCoversNativeControlsAndWideLayouts() {
        let kit = WebAppDocument.kitCSS
        for name in [".orbit-switch", ".orbit-switch:checked", ".orbit-segmented", ":has(input:checked)", "[aria-pressed=true]",
                     ".orbit-search", ".orbit-chevron", ".orbit-grid", ".orbit-stat", ".orbit-stat-value", ".orbit-stat-label",
                     ".orbit-badge", ".orbit-badge.secondary", ".orbit-section-footer", "dialog.orbit-sheet", ":focus-visible",
                     ".orbit-segmented>:active", ".orbit-page", ".orbit-page.wide", ".orbit-columns", ".orbit-split",
                     "container-type:inline-size", "@container (min-width:40rem)", "@media (prefers-reduced-motion:reduce)",
                     "--orbit-fill:", "--orbit-content-width:"] {
            #expect(kit.contains(name), "\(name)")
        }
        let selectors = Self.selectors(kit)
        #expect(selectors.count > 50)
        for selector in selectors {
            #expect(Self.specificityOutsideWhere(selector).isEmpty, "\(selector)")
            #expect(!selector.contains("::") || !Self.whereGroups(selector).contains { $0.contains("::") },
                    "a pseudo-element inside :where() drops the selector: \(selector)")
        }
        let script = WebAppDocument.layoutScript
        #expect(script.contains("--orbit-content-width") && script.contains("\"orbit-wide\", width >= \(WebAppDocument.wideContentWidth))"))
        #expect(script.contains("\"resize\"") && script.contains("\"orbit-theme\"") && !script.contains("__ORBIT_WIDE__"))
    }

    /// On the iPhone Duo's inner display the page keeps clear of the system column even where the safe area
    /// reports less; elsewhere (column width 0) the safe area alone counts.
    @Test func rightInsetCoversTheSystemColumn() {
        #expect(WebAppTheme.rightInset(safeArea: 0, systemColumn: 56) == 56)
        #expect(WebAppTheme.rightInset(safeArea: 62, systemColumn: 56) == 62)
        #expect(WebAppTheme.rightInset(safeArea: 0, systemColumn: 0) == 0)
        #expect(WebAppTheme.rightInset(safeArea: 47, systemColumn: 0) == 47)
    }

    /// The agent skill's test harness injects the same kit, so a page looks there as it does in Orbit.
    @Test func agentHarnessUsesTheSameKit() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let skill = try String(contentsOf: root.appending(path: "integrations/executor-orbit/skills/orbit-app/SKILL.md"), encoding: .utf8)
        #expect(skill.contains(WebAppDocument.kitCSS))
        #expect(skill.contains(WebAppDocument.baseStyle))
        #expect(skill.contains(WebAppDocument.systemStyle))
        #expect(skill.contains(WebAppDocument.layoutScript))
        #expect(skill.contains(WebAppDocument.viewport))
    }

    @Test func eachAppKeepsItsOwnStorage() throws {
        let agenda = try Self.agenda()
        var other = agenda
        other.id = "other"
        let id = WebAppDocument.dataStoreID(for: agenda)
        #expect(id == WebAppDocument.dataStoreID(for: agenda))
        #expect(id != WebAppDocument.dataStoreID(for: other))
        #expect(id.uuidString.dropFirst(14).first == "8")
    }

    @Test func bootstrapCarriesNoLiveData() throws {
        let app = try Self.agenda()
        let theme = WebAppTheme(dark: true, tint: "rgba(1, 2, 3, 1.0)", background: "rgba(0, 0, 0, 1.0)", surface: "#111",
                                text: "#fff", secondary: "#aaa", radius: 16, fontSize: 17, safeArea: (59, 0, 34, 0))
        let script = WebAppDocument.bootstrapScript(app: app, theme: theme)
        #expect(!script.contains("__ORBIT_BOOT__"))
        #expect(script.contains(#""--orbit-safe-top":"59px""#))
        #expect(script.contains(#""id":"agenda""#))
        #expect(!script.contains("calendar.today"))
        #expect(theme.css["--orbit-tint"] == "rgba(1, 2, 3, 1.0)")
    }

    @Test func errorReportsKeepNoMessages() {
        let report = WebAppErrorReport(Self.message(["kind": "error", "name": "TypeError", "line": 12, "column": 5, "message": "Call Mo"]))
        #expect(report?.logLine == "JS TypeError at 12:5")
        #expect(WebAppErrorReport(Self.message(["kind": "error", "name": "Call Mo at 9", "line": 1]))?.name == "Error")
        #expect(WebAppErrorReport(Self.message(["kind": "rejection", "name": "object"]))?.logLine == "unhandled rejection (object)")
        #expect(WebAppErrorReport(Self.message(["kind": "log", "name": "x"])) == nil)
        #expect(WebAppErrorReport("{") == nil)
    }

    @Test func sampleKeepsAnExistingApp() throws {
        let store = MiniAppStore(directory: Fixtures.temporaryDirectory())
        let data = try Data(contentsOf: Fixtures.docURL("examples/agenda.miniapp.json"))
        #expect(WebAppSample.install(data, store: store))
        var edited = try #require(store.manifest(id: "agenda"))
        edited.name = "Mine"
        try store.save(edited)
        #expect(WebAppSample.install(data, store: store))
        #expect(store.manifest(id: "agenda")?.name == "Mine")
        edited.version -= 1
        try store.save(edited)
        #expect(WebAppSample.install(data, store: store))
        #expect(store.manifest(id: "agenda")?.name == "Agenda")
        #expect(!WebAppSample.install(Data("{}".utf8), store: store))
    }

    @Test func eachSampleVersionInstallsOnce() throws {
        let store = MiniAppStore(directory: Fixtures.temporaryDirectory())
        let defaults = try #require(UserDefaults(suiteName: "sample-\(UUID())"))
        let data = try Data(contentsOf: Fixtures.docURL("examples/agenda.miniapp.json"))
        var newer = try MiniAppManifest.decode(data)
        newer.version += 1
        WebAppSample.installIfNeeded(data, store: store, defaults: defaults)
        #expect(store.manifest(id: "agenda") != nil)
        try store.delete(id: "agenda")
        WebAppSample.installIfNeeded(data, store: store, defaults: defaults)
        #expect(store.manifest(id: "agenda") == nil)
        WebAppSample.installIfNeeded(try newer.encoded(), store: store, defaults: defaults)
        #expect(store.manifest(id: "agenda")?.version == newer.version)

        let upgraded = MiniAppStore(directory: Fixtures.temporaryDirectory())
        let legacy = try #require(UserDefaults(suiteName: "sample-\(UUID())"))
        legacy.set(true, forKey: WebAppSample.legacyInstalledKey)
        var old = newer
        old.version = 2
        WebAppSample.installIfNeeded(try old.encoded(), store: upgraded, defaults: legacy)
        #expect(upgraded.manifest(id: "agenda") == nil)
        WebAppSample.installIfNeeded(data, store: upgraded, defaults: legacy)
        #expect(upgraded.manifest(id: "agenda") != nil)
    }

    @Test func agendaUsesTheKit() throws {
        let html = try #require(try Self.agenda().web?.html)
        for name in ["orbit-list", "orbit-row", "orbit-checkbox", "orbit-section-header", "orbit-empty"] {
            #expect(html.contains(name), "\(name)")
        }
        #expect(html.contains("orbit.haptic("))
    }

    @Test func eventIDsNameOneOccurrence() {
        let start = Fixtures.date("2026-12-14T10:00:00Z")
        let id = WebEventID.make(identifier: "A1:B2|x", start: start)
        let parsed = WebEventID.parse(id)
        #expect(parsed?.identifier == "A1:B2|x")
        #expect(parsed?.start == start)
        for garbage in ["abc", "abc|", "|1765706400", "abc|inf", "abc|nan", "abc|1e400", "abc|1.5", "abc|9223372036854775807",
                        "abc|-9223372036854775808"] {
            #expect(WebEventID.parse(garbage) == nil, "\(garbage)")
        }
    }

    @Test func pageStaysOnItsDocument() throws {
        let document = URL(string: "orbit-app://agenda/")!
        func decide(_ url: String, _ target: WebNavigation.Target = .mainFrame, _ kind: WebNavigation.Kind = .other,
                    current: URL? = document, loaded: Bool = true) -> WebNavigation.Decision {
            WebNavigation.decide(URL(string: url), target: target, kind: kind, app: "agenda", current: current, loaded: loaded)
        }
        #expect(decide("orbit-app://agenda/", loaded: false) == .loadDocument)
        #expect(decide("orbit-app://agenda/") == .cancel)
        #expect(decide("orbit-app://agenda/#notes", .mainFrame, .link) == .allow)
        #expect(decide("orbit-app://agenda/#notes") == .allow)
        #expect(decide("orbit-app://agenda/#notes", .mainFrame, .reload, current: URL(string: "orbit-app://agenda/#notes")) == .cancel)
        #expect(decide("orbit-app://agenda/#notes", .mainFrame, .formSubmission) == .cancel)
        #expect(decide("orbit-app://agenda/sub#notes", .mainFrame, .link, current: URL(string: "orbit-app://agenda/sub#top")) == .allow)
        #expect(decide("orbit-app://agenda/other#notes", .mainFrame, .link) == .openOutside)
        #expect(decide("orbit-app://other/#notes") == .cancel)
        #expect(decide("orbit-app://agenda/sub", .mainFrame, .backForward) == .allow)
        #expect(decide("https://example.com/", .mainFrame, .link) == .openOutside)
        #expect(decide("https://example.com/") == .cancel)
        #expect(decide("https://example.com/", .newWindow) == .openOutside)
        #expect(decide("https://example.com/", .subframe) == .allow)
        #expect(decide("orbit-app://agenda/", .subframe) == .cancel)
        #expect(decide("ORBIT-APP://agenda/frame.html", .subframe) == .cancel)
        #expect(WebNavigation.decide(URL(string: "orbit-app://agenda/#x"), target: .mainFrame, kind: .link, app: "agenda", current: document,
                                     loaded: true, download: true) == .cancel)
    }

    @Test func backBelongsToTheNewestPageOfAnApp() {
        final class Page {}
        var registry = WebPageRegistry<Page>()
        let app = Page(), preview = Page()
        registry.add(app, for: "agenda")
        registry.add(preview, for: "agenda")
        #expect(registry.current("agenda") === preview)
        registry.remove(preview, for: "agenda")
        #expect(registry.current("agenda") === app)
        do {
            let gone = Page()
            registry.add(gone, for: "agenda")
        }
        #expect(registry.current("agenda") === app)
        registry.remove(app, for: "agenda")
        #expect(registry.current("agenda") == nil)
    }

    @Test func hapticsAreChecked() async throws {
        let zone = Fixtures.berlin
        #expect(WebBridgeCall.parse(Self.message(["method": "haptic", "params": ["style": "selection"]]), timeZone: zone) == .success(.haptic(.selection)))
        for params: [String: Any] in [[:], ["style": "buzz"], ["style": "light", "times": 3]] {
            guard case .failure(let error) = WebBridgeCall.parse(Self.message(["method": "haptic", "params": params]), timeZone: zone) else {
                Issue.record("accepted \(params)")
                continue
            }
            #expect(error.code == .invalidParams)
        }
        let bridge = try Self.bridge(Self.system())
        #expect(await bridge.handle(Self.message(["method": "haptic", "params": ["style": "success"]])) == .success(.haptic(.success)))
        let script = WebAppDocument.bootstrapScript(app: try Self.agenda(), theme: WebAppTheme(
            dark: false, tint: "#000", background: "#fff", surface: "#fff", text: "#000", secondary: "#888", radius: 12, fontSize: 17,
            safeArea: (0, 0, 0, 0)))
        #expect(script.contains(#"const haptics = ["light","medium","heavy","selection","success","warning","error"];"#))
    }

    @Test func pagesThatOptOutKeepTheirBoxModel() {
        let bare = WebAppDocument.prepare(MiniAppWeb(html: "<html><body>x</body></html>", baseStyle: false))
        let based = WebAppDocument.prepare(MiniAppWeb(html: "<html><body>x</body></html>"))
        let universal = ":where(*,*::before,*::after){box-sizing:border-box}"
        #expect(!bare.contains(universal))
        #expect(based.contains(universal))
        #expect(WebAppDocument.kitCSS.hasPrefix(":where(.orbit-list,.orbit-row,.orbit-card,.orbit-button,.orbit-input,.orbit-checkbox,"))
        #expect(WebAppDocument.kitCSS.contains(".orbit-page){box-sizing:border-box}"))
        #expect(!WebAppDocument.systemStyle.contains("user-select:none!important;-webkit-user-drag"))
        #expect(WebAppDocument.systemStyle.contains("img:not([draggable=true]),a:not([draggable=true]){-webkit-user-drag:none}"))
    }

    // MARK: Executor

    static func executor(_ results: [ExecutorToolResult], decision: ExecutorApproval.Decision = .accept)
        -> (FakeExecutor, FakeBrowser, WebExecutor, Asked) {
        let caller = FakeExecutor(results), browser = FakeBrowser(), asked = Asked()
        let access = WebExecutor(caller: caller, browser: browser) { approval in
            asked.append(approval)
            return decision
        }
        return (caller, browser, access, asked)
    }

    @Test(arguments: ["tools.executor.appManagement.deploy", "tools.Executor.apps.remove", "tools.executor", #"tools["executor"].apps.remove"#,
                      "tools['executor'].apps.remove", "tools[`executor`].apps.remove", #"tools[ "executor" ].apps.remove"#,
                      #"tools ["executor"].apps.remove"#, "tools . executor.apps.remove", #"tools["exec\u0075tor"].apps.remove"#])
    func executorManagementToolsAreRefused(_ path: String) {
        for method in ["executor.call", "executor.describe"] {
            let params: [String: Any] = method == "executor.call" ? ["path": path] : ["paths": [path]]
            guard case .failure(let error) = WebBridgeCall.parse(Self.message(["method": method, "params": params]), timeZone: Fixtures.berlin) else {
                Issue.record("\(method) \(path) was accepted")
                continue
            }
            #expect(error.code == .permissionDenied || error.code == .invalidParams)
        }
    }

    @Test func otherAppsNamedLikeExecutorStayAllowed() {
        #expect(WebBridgeCall.namespace(of: "tools.executor-orbit.validate") == "executor-orbit")
        #expect(WebBridgeCall.namespace(of: #"tools["executor"].x"#) == "executor")
        #expect(WebBridgeCall.parse(Self.message(["method": "executor.call", "params": ["path": "tools.executor-orbit.validate"]]),
                                    timeZone: Fixtures.berlin) == .success(.executorCall(path: "tools.executor-orbit.validate", input: [:])))
        #expect(WebBridgeCall.parse(Self.message(["method": "executor.call", "params": ["path": "tools.orbit.miniapps.list"]]),
                                    timeZone: Fixtures.berlin) == .success(.executorCall(path: "tools.orbit.miniapps.list", input: [:])))
    }

    @Test func executorCallsAreChecked() {
        let zone = Fixtures.berlin
        #expect(WebBridgeCall.parse(Self.message(["method": "executor.call", "params": ["path": "tools.gmail.listMessages", "input": ["max": 5]]]),
                                    timeZone: zone) == .success(.executorCall(path: "tools.gmail.listMessages", input: ["max": 5])))
        #expect(WebBridgeCall.parse(Self.message(["method": "executor.call", "params": ["path": #"tools["t3-code"].t3_thread_read"#]]),
                                    timeZone: zone) == .success(.executorCall(path: #"tools["t3-code"].t3_thread_read"#, input: [:])))
        #expect(WebBridgeCall.parse(Self.message(["method": "executor.search", "params": ["query": "gmail", "limit": 5]]), timeZone: zone)
            == .success(.executorSearch(["query": "gmail", "limit": 5])))
        #expect(WebBridgeCall.parse(Self.message(["method": "executor.describe", "params": ["paths": ["tools.gmail.readMessage"]]]), timeZone: zone)
            == .success(.executorDescribe(["tools.gmail.readMessage"])))
        let failures: [[String: Any]] = [
            ["method": "executor.call", "params": ["input": [:]]],
            ["method": "executor.call", "params": ["path": "gmail.listMessages"]],
            ["method": "executor.call", "params": ["path": "tools.gmail list"]],
            ["method": "executor.call", "params": ["path": "tools.gmail.listMessages", "input": [1, 2]]],
            ["method": "executor.call", "params": ["path": "tools.gmail.listMessages", "approve": true]],
            ["method": "executor.search", "params": ["limit": 500]],
            ["method": "executor.search", "params": ["query": 3]],
            ["method": "executor.describe", "params": ["paths": []]],
            ["method": "executor.describe", "params": ["paths": ["readMessage"]]],
        ]
        for message in failures {
            guard case .failure(let error) = WebBridgeCall.parse(Self.message(message), timeZone: zone) else {
                Issue.record("accepted \(message)")
                continue
            }
            #expect(error.code == .invalidParams)
        }
    }

    @Test func executorReachesAppTools() async throws {
        let bridge = try Self.bridge(Self.system())
        let (caller, browser, access, _) = Self.executor([.value(["messages": [["id": "m1"]]])])
        bridge.executor = { access }
        let value = try await Self.reply(bridge, "executor.call", ["path": "tools.gmail.listMessages", "input": ["max": 5]]).get()
        #expect(value == ["messages": [["id": "m1"]]])
        #expect(caller.calls.map(\.path) == ["tools.gmail.listMessages"])
        #expect(caller.calls.first?.input == ["max": 5])
        let found = try await Self.reply(bridge, "executor.search", ["query": "gmail"]).get()
        #expect(found == browser.result)
        #expect(browser.searches == [["query": "gmail"]])
        let described = try await Self.reply(bridge, "executor.describe", ["paths": ["tools.gmail.readMessage"]]).get()
        #expect(described["items"]?.array?.first?["path"] == "tools.gmail.readMessage")
    }

    @Test func executorApprovalsAskTheUser() async throws {
        let approval = ExecutorApproval(requestID: "r1", message: "Send an e-mail?")
        let bridge = try Self.bridge(Self.system())
        let (caller, _, access, asked) = Self.executor([.approvalRequired(approval), .value(["sent": true])])
        bridge.executor = { access }
        #expect(try await Self.reply(bridge, "executor.call", ["path": "tools.gmail.send", "input": [:]]).get() == ["sent": true])
        #expect(asked.approvals == [approval])
        #expect(caller.resumed.map(\.1) == [.accept])

        // Executor may answer a decline with a failed or empty result: the page always sees `cancelled`.
        let (declinedCaller, _, declined, _) = Self.executor([.approvalRequired(approval), .value(.null)], decision: .decline)
        bridge.executor = { declined }
        guard case .failure(let error) = await Self.reply(bridge, "executor.call", ["path": "tools.gmail.send"]) else {
            Issue.record("ran without approval")
            return
        }
        #expect(error.code == .cancelled)
        #expect(declinedCaller.resumed.map(\.1) == [.decline])
    }

    @Test func executorFailuresAreUnavailable() async throws {
        let bridge = try Self.bridge(Self.system())
        guard case .failure(let offline) = await Self.reply(bridge, "executor.search", ["query": "gmail"]) else {
            Issue.record("answered without Executor")
            return
        }
        #expect(offline.code == .unavailable)
        #expect(offline.message.contains("Executor"))
        let (caller, _, access, _) = Self.executor([])
        caller.failures["tools.gmail.send"] = .toolFailed("Gmail is not connected.")
        bridge.executor = { access }
        guard case .failure(let failed) = await Self.reply(bridge, "executor.call", ["path": "tools.gmail.send"]) else {
            Issue.record("a failed tool answered")
            return
        }
        #expect(failed == WebBridgeError(.unavailable, "Gmail is not connected."))
    }

    @Test func pagesGetTheExecutorNamespace() throws {
        let script = WebAppDocument.bootstrapScript(app: try Self.agenda(), theme: WebAppTheme(
            dark: false, tint: "#000", background: "#fff", surface: "#fff", text: "#000", secondary: "#888", radius: 12, fontSize: 17,
            safeArea: (0, 0, 0, 0)))
        for method in ["executor.call", "executor.search", "executor.describe"] {
            #expect(script.contains(#"call("\#(method)""#))
        }
    }
}

/// The approvals a page's Executor calls asked for.
final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [ExecutorApproval] = []

    var approvals: [ExecutorApproval] { lock.withLock { asked } }

    func append(_ approval: ExecutorApproval) {
        lock.withLock { asked.append(approval) }
    }
}

@MainActor
final class FakeWebHealth: WebHealth {
    var access = HealthAccessState.notRequested
    var points: [String: DataPoint] = [:]
    var reads: [Set<String>] = []
    var requests = 0

    func read(_ keys: Set<String>) async -> DataContext {
        reads.append(keys)
        return DataContext(snapshot: DataSnapshot(points: points), date: WebRuntimeTests.now, locale: Locale(identifier: "en_US"),
                           timeZone: WebRuntimeTests.berlin.timeZone)
    }

    func requestAccess() async {
        requests += 1
        access = .requested
    }
}

/// HealthReader's contract without HealthKit: failing keys are reported, keys without a sample are left out.
@MainActor
struct FakeHealthReader {
    var failing: Set<String>
    var values: [String: Double]

    func read(_ keys: Set<String>) -> HealthRead {
        var points: [String: DataPoint] = [:]
        for key in keys.subtracting(failing) {
            if let value = values[key] { points[key] = DataPoint(.number(value), updatedAt: WebRuntimeTests.now) }
        }
        return HealthRead(points: points, failed: keys.intersection(failing))
    }
}
