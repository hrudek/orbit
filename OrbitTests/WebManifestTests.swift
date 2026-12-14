import Foundation
import Testing

struct WebManifestTests {
    struct Case: Decodable {
        var file: String
        var valid: Bool
        var path: String?
    }

    static func cases() throws -> [Case] {
        struct Index: Decodable { var cases: [Case] }
        return try JSONDecoder().decode(Index.self, from: Data(contentsOf: Fixtures.docURL("fixtures/manifests/cases.json"))).cases
    }

    /// The issue paths a manifest reports, or `[path]` of the field that made decoding fail.
    static func problems(_ data: Data) -> [String] {
        do {
            return MiniAppValidator.issues(in: try MiniAppManifest.decode(data)).map(\.path)
        } catch MiniAppFormatError.webNeedsFormatVersion2 {
            return ["web"]
        } catch MiniAppFormatError.unsupportedBridgeVersion {
            return ["web.bridgeVersion"]
        } catch DecodingError.keyNotFound(let key, let context) {
            return [(context.codingPath + [key]).map(\.stringValue).joined(separator: ".")]
        } catch {
            return ["\(error)"]
        }
    }

    @Test(arguments: try cases())
    func sharedFixture(_ fixture: Case) throws {
        let data = try Data(contentsOf: Fixtures.docURL("fixtures/manifests/\(fixture.file)"))
        let problems = Self.problems(data)
        if fixture.valid {
            #expect(problems == [], "\(fixture.file)")
        } else {
            #expect(problems.first == fixture.path, "\(fixture.file): \(problems)")
        }
    }

    @Test func oversizedPageIsInvalid() throws {
        var manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-minimal.json")))
        let padding = String(repeating: "ä", count: MiniAppWeb.maxHTMLBytes / 2)
        manifest.web?.html = "<html><body>\(padding)</body></html>"
        #expect(MiniAppValidator.issues(in: manifest).map(\.path) == ["web.html"])
        manifest.web?.html = "<html><body>\(padding.dropLast(20))</body></html>"
        #expect(MiniAppValidator.issues(in: manifest) == [])
    }

    @Test func webAppWithoutLayoutRoundTripsWithoutLayout() throws {
        let data = try Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-minimal.json"))
        let manifest = try MiniAppManifest.decode(data)
        #expect(manifest.isWebApp)
        #expect(manifest.layout == .empty)
        #expect(manifest.web?.bridgeVersion == 1)
        let encoded = try manifest.encoded()
        let object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["layout"] == nil)
        #expect(try MiniAppManifest.decode(encoded) == manifest)
    }

    @Test func versionOneEncodingIsUnchanged() throws {
        let data = try Data(contentsOf: Fixtures.docURL("examples/steps.miniapp.json"))
        let manifest = try MiniAppManifest.decode(data)
        let original = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let encoded = try #require(try JSONSerialization.jsonObject(with: manifest.encoded()) as? NSDictionary)
        #expect(encoded == original)
        #expect(!manifest.isWebApp)
    }

    @Test func declaredWebActionsJoinTheGrantList() throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-full.json")))
        #expect(manifest.actionIDs == ["health.logWater", "reminders.create"])
        #expect(manifest.isInteractive)
    }

    @Test func pagesRunOnlyHealthCalendarAndReminderActions() {
        #expect(MiniAppWeb.allows(action: "health.logWater"))
        #expect(MiniAppWeb.allows(action: "calendar.createEvent"))
        #expect(MiniAppWeb.allows(action: "reminders.deleteLast"))
        for id in ["system.openURL", "system.runShortcut", "system.copy", "system.haptic", "notifications.schedule",
                   "contacts.create", "state.increment", "health.fly"] {
            #expect(!MiniAppWeb.allows(action: id), "\(id)")
        }
    }

    @Test func externalResourcesAreFound() {
        let html = """
        <script>inline()</script><SCRIPT type="module" SRC='/app.js'></SCRIPT><script src="data:text/javascript,1"></script>
        <link rel=stylesheet href=//cdn.example.com/a.css><link rel="icon" href="data:,"><link href="http://x.test/b.css">
        """
        #expect(MiniAppValidator.externalResources(in: html) == ["<script src>", "<link href>", "<link href>"])
    }

    @Test func watchGetsWebAppsWithoutTheirPage() throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-full.json")))
        let payload = WatchPayload(miniApps: [manifest], snapshot: DataSnapshot())
        #expect(payload.miniApps[0].web?.html == "")
        #expect(payload.miniApps[0].layout == manifest.layout)
        let restored = try #require(WatchPayload(context: try payload.context()))
        #expect(restored.miniApps.map(\.id) == [manifest.id])
    }
}
