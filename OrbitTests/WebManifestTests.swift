import Foundation
import Testing

struct WebManifestTests {
    struct Case: Decodable {
        var file: String
        var valid: Bool
        var path: String?
    }

    struct Generated: Decodable {
        struct Page: Decodable {
            var prefix: String
            var `repeat`: String
            var suffix: String
            var utf8Bytes: Int
        }

        var name: String
        var from: String
        var html: Page
        var valid: Bool
        var path: String?

        /// The `from` manifest with a page of exactly `utf8Bytes` bytes.
        func manifest() throws -> MiniAppManifest {
            var manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/\(from)")))
            let fill = html.utf8Bytes - html.prefix.utf8.count - html.suffix.utf8.count
            manifest.web?.html = html.prefix + String(repeating: html.repeat, count: fill / html.repeat.utf8.count) + html.suffix
            return manifest
        }
    }

    struct Index: Decodable {
        var cases: [Case]
        var generated: [Generated]
    }

    static func index() throws -> Index {
        try JSONDecoder().decode(Index.self, from: Data(contentsOf: Fixtures.docURL("fixtures/manifests/cases.json")))
    }

    static func cases() throws -> [Case] {
        try index().cases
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

    @Test func generatedFixtures() throws {
        let generated = try Self.index().generated
        #expect(generated.count == 2)
        for fixture in generated {
            let manifest = try fixture.manifest()
            #expect(manifest.web?.html.utf8.count == fixture.html.utf8Bytes, "\(fixture.name)")
            let issues = MiniAppValidator.issues(in: manifest)
            #expect(issues.first?.path == fixture.path, "\(fixture.name): \(issues)")
            if !fixture.valid {
                #expect(issues.first?.message == "\(fixture.html.utf8Bytes) UTF-8 bytes, at most 262144")
            }
        }
    }

    @Test func pageSizeCountsBytesNotCharacters() throws {
        var manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-minimal.json")))
        manifest.web?.html = "<html><body>" + String(repeating: "ä", count: MiniAppWeb.maxHTMLBytes / 2) + "</body></html>"
        #expect(MiniAppValidator.issues(in: manifest).map(\.path) == ["web.html"])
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
        <script data-src="https://x.test/a.js"></script><link href="css/app.css"><link href="&#104;ttps://x.test/c.css">
        <script title='a > b' src=https://x.test/d.js></script><!-- <script src="https://x.test/e.js"></script> -->
        <script src="data:x" src="https://x.test/f.js"></script><img src="https://x.test/g.png">
        """
        #expect(MiniAppValidator.externalResources(in: html) == [
            "<script src>", "<link href>", "<link href>", "<link href>", "<script src>", "<script src>",
        ])
    }

    @Test func storeKeepsWebAppsButDoesNotShowThem() throws {
        let store = MiniAppStore(directory: Fixtures.temporaryDirectory())
        for file in ["v1-layout.json", "v2-web-minimal.json"] {
            try store.save(try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/\(file)"))))
        }
        #expect(store.all().map(\.id) == ["fixture-web", "fixture-v1"])
        #expect(store.shown().map(\.id) == ["fixture-v1"])
        #expect(store.manifest(id: "fixture-web")?.isWebApp == true)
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
