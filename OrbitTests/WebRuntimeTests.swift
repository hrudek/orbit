import Foundation
import Testing

struct WebRuntimeTests {
    static func agenda() throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/agenda.miniapp.json")))
    }

    static func message(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    static let berlinContext: DataContext = {
        let now = Fixtures.date("2026-12-14T09:00:00Z")
        var points: [String: DataPoint] = [:]
        let values: [String: DataValue] = [
            "calendar.today.count": .number(3), "calendar.today.remaining": .number(2), "calendar.tomorrow.count": .number(1),
            "calendar.freeUntil": .date(Fixtures.date("2026-12-14T10:00:00Z")),
            "calendar.next.title": .text("Standup"), "calendar.next.start": .date(Fixtures.date("2026-12-14T10:00:00Z")),
            "calendar.next.end": .date(Fixtures.date("2026-12-14T10:15:00Z")), "calendar.next.calendar": .text("Work"),
            "calendar.next.color": .text("#3366FF"),
            "reminders.open.count": .number(4), "reminders.today.count": .number(1), "reminders.overdue.count": .number(0),
            "reminders.next.title": .text("Call Mo"), "reminders.next.list": .text("Home"),
        ]
        for (key, value) in values { points[key] = DataPoint(value, updatedAt: now) }
        return DataContext(snapshot: DataSnapshot(points: points), date: now, locale: Fixtures.german, timeZone: Fixtures.berlin)
    }()

    @Test func agendaSampleIsAValidWebApp() throws {
        let app = try Self.agenda()
        #expect(app.isWebApp)
        #expect(MiniAppValidator.issues(in: app) == [])
        #expect(WebDataSource.allCases.allSatisfy { $0.isDeclared(by: app) })
    }

    @Test func callsAreCheckedBeforeAnythingRuns() {
        #expect(WebBridgeCall.parse(Self.message(["method": "data.get", "params": ["source": "calendar"]])) == .success(.dataGet(source: .calendar)))
        #expect(WebBridgeCall.parse(Self.message(["method": "close", "params": [:]])) == .success(.close))
        let failures: [(Any?, WebBridgeError.Code)] = [
            (["method": "data.get"], .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "health"]]), .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": "calendar", "range": "year"]]), .invalidParams),
            (Self.message(["method": "data.get"]), .invalidParams),
            (Self.message(["method": "actions.run", "params": [:]]), .notFound),
            ("not json", .invalidParams),
            (Self.message(["method": "data.get", "params": ["source": String(repeating: "x", count: 5000)]]), .invalidParams),
        ]
        for (body, code) in failures {
            guard case .failure(let error) = WebBridgeCall.parse(body) else {
                Issue.record("accepted \(String(describing: body))")
                continue
            }
            #expect(error.code == code)
        }
    }

    @Test func pagesReadOnlySourcesTheyDeclare() throws {
        var app = try Self.agenda()
        app.dataBindings = ["reminders.open.count"]
        var bridge = WebBridge(app: app)
        let calendar = bridge.handle(Self.message(["method": "data.get", "params": ["source": "calendar"]]), context: Self.berlinContext)
        guard case .failure(let error) = calendar else {
            Issue.record("calendar was readable")
            return
        }
        #expect(error.code == .permissionDenied)
        #expect(error.reply.hasPrefix("permission_denied: "))
        let reminders = bridge.handle(Self.message(["method": "data.get", "params": ["source": "reminders"]]), context: Self.berlinContext)
        guard case .success(.reply(let value)) = reminders else {
            Issue.record("reminders were not readable")
            return
        }
        #expect(value["counts"]?["open"] == .double(4))
    }

    @Test func calendarAndRemindersShapes() throws {
        let calendar = WebDataSource.calendar.result(Self.berlinContext)
        #expect(calendar["source"] == .string("calendar"))
        #expect(calendar["today"] == .object(["count": .double(3), "remaining": .double(2)]))
        #expect(calendar["busyUntil"] == .null)
        #expect(calendar["freeUntil"] == .string("2026-12-14T11:00:00+01:00"))
        #expect(calendar["events"] == .array([.object([
            "title": .string("Standup"), "start": .string("2026-12-14T11:00:00+01:00"), "end": .string("2026-12-14T11:15:00+01:00"),
            "location": .null, "calendar": .string("Work"), "color": .string("#3366FF"),
        ])]))
        let reminders = WebDataSource.reminders.result(Self.berlinContext)
        #expect(reminders["counts"] == .object(["open": .double(4), "today": .double(1), "overdue": .double(0)]))
        #expect(reminders["items"] == .array([.object(["title": .string("Call Mo"), "due": .null, "list": .string("Home")])]))
        let empty = WebDataSource.reminders.result(DataContext(snapshot: DataSnapshot()))
        #expect(empty["counts"] == .object(["open": .null, "today": .null, "overdue": .null]))
        #expect(empty["items"] == .array([]))
    }

    @Test func callsAreRateLimited() throws {
        var bridge = WebBridge(app: try Self.agenda())
        let now = Fixtures.date("2026-12-14T09:00:00Z")
        let body = Self.message(["method": "data.get", "params": ["source": "calendar"]])
        for _ in 0..<60 {
            guard case .success = bridge.handle(body, context: Self.berlinContext, now: now) else {
                Issue.record("limited too early")
                return
            }
        }
        guard case .failure(let error) = bridge.handle(body, context: Self.berlinContext, now: now) else {
            Issue.record("not limited")
            return
        }
        #expect(error.code == .rateLimited)
        guard case .success = bridge.handle(body, context: Self.berlinContext, now: now.addingTimeInterval(10)) else {
            Issue.record("still limited after the window")
            return
        }
    }

    @Test func policyComesBeforeThePagesMarkup() {
        let page = MiniAppWeb(html: "  <!DOCTYPE html><html><head><script>1</script></head><body></body></html>")
        let prepared = WebAppDocument.prepare(page)
        #expect(prepared.hasPrefix("  <!DOCTYPE html><meta http-equiv=\"Content-Security-Policy\""))
        #expect(prepared.contains("default-src 'none'; script-src 'unsafe-inline'"))
        #expect(prepared.contains("connect-src 'none'"))
        #expect(prepared.contains("id=\"orbit-base\""))
        let bare = WebAppDocument.prepare(MiniAppWeb(html: "<html><body>x</body></html>", baseStyle: false))
        #expect(bare.hasPrefix("<!DOCTYPE html><meta http-equiv=\"Content-Security-Policy\""))
        #expect(!bare.contains("orbit-base"))
        #expect(bare.contains("orbit-system"))
    }

    @Test func lockdownRemovesWebRTCForGood() {
        let script = WebAppDocument.lockdownScript
        for name in ["RTCPeerConnection", "webkitRTCPeerConnection", "RTCDataChannel", "RTCSessionDescription", "RTCIceCandidate"] {
            #expect(script.contains("\"\(name)\""), "\(name)")
        }
        #expect(script.contains("writable: false, configurable: false"))
        #expect(script.contains("contentWindow"))
        for hook in ["DOMNodeInserted", "MutationObserver", "lockFrames(child)", "\"innerHTML\"", "\"write\"", "createElementNS",
                     "lock(win, \"open\"", "\"attachShadow\"", "\"setHTMLUnsafe\"", "[\"load\", relock, true]"] {
            #expect(script.contains(hook), "\(hook)")
        }
        #expect(WebAppDocument.head.contains("x-dns-prefetch-control"))
    }

    @Test func contentRulesBlockEverythingButThePage() throws {
        let rules = try #require(try JSONSerialization.jsonObject(with: Data(WebAppDocument.contentRules.utf8)) as? [[String: Any]])
        let first = try #require(rules.first)
        #expect((first["trigger"] as? [String: String])?["url-filter"] == ".*")
        #expect((first["action"] as? [String: String])?["type"] == "block")
        let allowed = rules.dropFirst().compactMap { ($0["trigger"] as? [String: String])?["url-filter"] }
        #expect(allowed == ["^orbit-app:", "^data:", "^blob:", "^about:"])
        #expect(!allowed.contains { $0.contains("http") })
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
        #expect(!WebAppSample.install(Data("{}".utf8), store: store))
    }
}
