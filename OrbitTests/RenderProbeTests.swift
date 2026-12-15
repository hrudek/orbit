import Foundation
import Testing

/// Answers like a WebKit probe would, without WebKit.
final class FakeRenderProbe: PageRendering, @unchecked Sendable {
    enum Behavior {
        case reports([RenderProbeReport])
        case unavailable
        /// Waits until it is cancelled.
        case hangs
    }

    private let lock = NSLock()
    private var behaviors: [Behavior]
    private var count = 0
    var renders: Int { lock.withLock { count } }

    init(_ behaviors: [Behavior]) {
        self.behaviors = behaviors
    }

    func render(_ app: MiniAppManifest, files: [String: OrbitPackage.PublicFile]) async throws -> [RenderProbeReport] {
        let behavior = lock.withLock {
            count += 1
            return behaviors.isEmpty ? .reports([]) : behaviors.removeFirst()
        }
        switch behavior {
        case .reports(let reports): return reports
        case .unavailable: throw RenderProbeUnavailable(reason: "Orbit is not in the foreground")
        case .hangs:
            try await Task.sleep(for: .seconds(60))
            return []
        }
    }
}

struct RenderProbeTests {
    static let phone = RenderProbeViewport.phone.label
    static let duo = RenderProbeViewport.duo.label

    /// The agent skill's harness runs the same checks, so a page passes or fails the same way there and in Orbit.
    @Test func agentHarnessInspectsLikeTheProbe() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let skill = try String(contentsOf: root.appending(path: "integrations/executor-orbit/skills/orbit-app/SKILL.md"), encoding: .utf8)
        #expect(skill.contains("const inspect = \(RenderProbe.inspect);\n"))
    }

    @Test func readsThePagesReport() throws {
        let json = #"{"errors":["TypeError: x is undefined (line 3)"],"blocked":[],"blank":true,"problems":["touch target 20×20 px (at least 44×44): button"]}"#
        let report = try #require(RenderProbeReport(viewport: Self.phone, json: json, waitsOnExecutor: true))
        #expect(report == RenderProbeReport(viewport: Self.phone, errors: ["TypeError: x is undefined (line 3)"], blank: true,
                                            problems: ["touch target 20×20 px (at least 44×44): button"], waitsOnExecutor: true))
        #expect(RenderProbeReport(viewport: Self.phone, json: "not json", waitsOnExecutor: false) == nil)
    }

    @Test func errorsBlankPagesAndSidewaysScrollingFail() {
        let result = RenderProbeResult([RenderProbeReport(viewport: Self.phone, errors: ["TypeError: x is undefined (line 3)"], blank: true,
                                                          problems: ["scrolls sideways: 600 px wide in a 393 px viewport"])])
        #expect(result.failures == [
            "web.html (rendered on the phone 393×852): the page throws TypeError: x is undefined (line 3)",
            "web.html (rendered on the phone 393×852): the page shows nothing after loading; render content or an empty state",
            "web.html (rendered on the phone 393×852): scrolls sideways: 600 px wide in a 393 px viewport; make every element fit the screen width",
        ])
        #expect(result.warnings.isEmpty)
    }

    @Test func smallTextAndTargetsOnlyWarn() {
        let result = RenderProbeResult([RenderProbeReport(viewport: Self.phone, problems: [
            "text at 12 px (at least 13): span.note \"Hinweis\"",
            "text at 9 px (at least 13): span.tiny \"klein\"",
            "touch target 20×20 px (at least 44×44): button \"x\"",
        ])])
        #expect(result.failures.isEmpty)
        #expect(result.warnings == [
            "web.html (rendered on the phone 393×852): text at 9 px: span.tiny \"klein\"",
            "web.html (rendered on the phone 393×852): touch target 20×20 px (at least 44×44): button \"x\"",
        ])
    }

    /// A library from a CDN or data from Executor never arrives in the probe; what follows from that is no failure.
    @Test func blockedLoadsAndExecutorWaitsOnlyWarn() {
        let offline = RenderProbeResult([RenderProbeReport(viewport: Self.phone, errors: ["ReferenceError: Chart is not defined"],
                                                           blocked: ["https://cdn.example/chart.js"], blank: true)])
        #expect(offline.failures.isEmpty)
        #expect(offline.warnings.count == 3)
        #expect(offline.warnings.last?.hasSuffix("blocked loads (the check runs offline): https://cdn.example/chart.js") == true)

        let waiting = RenderProbeResult([RenderProbeReport(viewport: Self.phone, blank: true, waitsOnExecutor: true)])
        #expect(waiting.failures.isEmpty)
        #expect(waiting.warnings.count == 1)
    }

    @Test func aProblemOnBothScreensIsReportedOnce() {
        let error = ["TypeError: x is undefined (line 3)"]
        let result = RenderProbeResult([RenderProbeReport(viewport: Self.phone, errors: error),
                                        RenderProbeReport(viewport: Self.duo, errors: error,
                                                          problems: ["scrolls sideways: 1200 px wide in a 1000 px viewport"])])
        #expect(result.failures.count == 2)
        #expect(result.failures[0].contains("phone 393×852"))
        #expect(result.failures[1].contains("unfolded Duo 1000×700"))
        #expect(RenderProbeResult([]).logLine(duration: .milliseconds(1250)) == "Render probe: passed, 0 warning(s) in 1250 ms")
    }

    @Test func theDuoKeepsClearOfTheSystemColumn() {
        #expect(RenderProbeViewport.duo.theme.css["--orbit-safe-right"] == "56px")
        #expect(RenderProbeViewport.phone.theme.css["--orbit-safe-right"] == "0px")
    }

    @Test func theProbePolicyClosesTheNetworkButNotItsOrigin() throws {
        let page = WebAppDocument.prepare(MiniAppWeb(bridgeVersion: 1, html: WebAppGenerationTests.page), extraHead: RenderProbe.head)
        let probe = try #require(page.range(of: RenderProbe.head))
        let orbit = try #require(page.range(of: WebAppDocument.head))
        #expect(probe.upperBound == orbit.lowerBound)
        #expect(RenderProbe.contentSecurityPolicy.contains("connect-src 'self'"))
        #expect(!RenderProbe.contentSecurityPolicy.contains("https:"))
        let rules = try JSONValue.decode(Data(RenderProbe.contentRules.utf8))
        #expect(rules.array?.count == 2)
    }

    @Test func withTimeoutGivesUp() async throws {
        await #expect(throws: RenderProbeUnavailable.self) {
            try await RenderProbe.withTimeout(.milliseconds(20)) {
                try await Task.sleep(for: .seconds(60))
            }
        }
        #expect(try await RenderProbe.withTimeout(.seconds(5)) { 7 } == 7)
    }

    /// `window.orbit` in the probe: access granted, empty, and writes resolve without a real store.
    @MainActor @Test func probeDataIsGrantedAndEmpty() async throws {
        let bridge = WebBridge(app: try WebRuntimeTests.agenda(), system: ProbeWebSystem()) { _ in false }
        let reminders = try await WebRuntimeTests.reply(bridge, "data.get", ["source": "reminders"]).get()
        #expect(reminders["access"]?.string == "granted")
        #expect(reminders["items"]?.array == [])
        let calendar = try await WebRuntimeTests.reply(bridge, "data.get", ["source": "calendar"]).get()
        #expect(calendar["access"]?.string == "granted")
        #expect(calendar["events"]?.array == [])
        let created = try await WebRuntimeTests.reply(bridge, "reminders.create", ["title": "Milch"]).get()
        #expect(created["title"]?.string == "Milch")
        guard case .failure(let declined) = await WebRuntimeTests.reply(bridge, "reminders.delete", ["id": "probe-reminder"]) else {
            Issue.record("a delete in the probe ran")
            return
        }
        #expect(declined.code == .cancelled)
    }
}
