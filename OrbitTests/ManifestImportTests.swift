import Foundation
import Testing

struct ManifestImportTests {
    private func failure(_ text: String) -> ManifestImportError? {
        do {
            _ = try ManifestImport.manifest(from: Data(text.utf8))
            return nil
        } catch {
            return error
        }
    }

    private func changed(_ key: String, _ value: JSONValue?) throws -> String {
        var fields = try #require(try JSONValue.decode(Data(AIFixtures.manifestJSON.utf8)).object)
        fields[key] = value
        return String(decoding: try JSONValue.object(fields).encoded(), as: UTF8.self)
    }

    @Test func readsAnAppAWidgetAndOneFencedBlock() throws {
        #expect(try ManifestImport.manifest(from: Data(AIFixtures.manifestJSON.utf8)).id == "hello")
        #expect(try ManifestImport.manifest(from: Data(WidgetOnlyTests.widgetJSON.utf8)).isWidgetOnly)
        #expect(try ManifestImport.manifest(from: Data("\n```json\n\(AIFixtures.manifestJSON)\n```\n".utf8)).id == "hello")
    }

    @Test func everyDeclarativeExampleImports() throws {
        for name in ["lock-screen", "sleep", "steps", "steps-ring", "water", "weather", "kalenderblatt"] {
            let data = try Data(contentsOf: Fixtures.docURL("examples/\(name).miniapp.json"))
            #expect(throws: Never.self, "\(name)") { try ManifestImport.manifest(from: data) }
        }
    }

    @Test func rejectsProseTrailingObjectsArchivesAndLargeFiles() {
        let json = AIFixtures.manifestJSON
        for text in ["", "Here is your app: \(json)", "\(json)\n\(json)", "\(json) Enjoy!", "[\(json)]", "{\"id\": ",
                     "```json\n\(json)\n```\nand\n```json\n\(json)\n```"] {
            #expect(failure(text) != nil, "\(text.prefix(40))")
        }
        #expect(throws: ManifestImportError.self) { try ManifestImport.manifest(from: Data([0x50, 0x4B, 0x03, 0x04, 0xFF, 0xFE])) }
        #expect(throws: ManifestImportError(reason: "The file is larger than 1 MB.")) {
            try ManifestImport.manifest(from: Data(repeating: 0x20, count: ManifestImport.maxBytes + 1))
        }
    }

    @Test func webPackagesAndExecutorQueriesNeedADeployment() throws {
        let query: JSONValue = ["mails": ["source": "executor", "path": "tools.inbox.important"]]
        for (key, value) in [("web", ["bridgeVersion": 1, "html": "<p>x</p>"]), ("package", ["formatVersion": 1]), ("queries", query)] as [(String, JSONValue)] {
            let error = try #require(failure(try changed(key, value)))
            #expect(error.needsExecutor && error.reason == ManifestImportError.executorReason, "\(key)")
            #expect(error.path?.hasPrefix(key) == true)
        }
    }

    @Test func namesTheFirstFailingPath() throws {
        #expect(failure(try changed("name", nil)) == ManifestImportError(path: "name", reason: "is missing"))
        #expect(failure(try changed("version", "1"))?.path == "version")
        #expect(failure(try changed("formatVersion", 3))?.path == "formatVersion")
        #expect(failure(try changed("formatVersion", 2))?.path == "layout")
        #expect(failure(try changed("state", 4))?.path == "state")
        #expect(failure(try changed("tint", "not-a-color"))?.path == "tint")
        #expect(failure(try changed("widgets", ["systemTiny": ["type": "divider"]]))?.path == "widgets.systemTiny")
        #expect(failure(try changed("dataBindings", ["health.nothing"]))?.path == "dataBindings[0]")
        #expect(failure(try changed("id", "Bad ID"))?.path == "id")
    }

    @Test func aFileIsReadUpToTheLimit() throws {
        let file = Fixtures.temporaryDirectory()
        try Data(repeating: 0x20, count: ManifestImport.maxBytes + 500).write(to: file)
        #expect(try ManifestImport.read(file).count == ManifestImport.maxBytes + 1)
    }

    @Test func localIDsAreFreshAndRecognized() {
        let id = LocalApps.makeID(existing: [])
        #expect(LocalApps.isLocal(id) && MiniAppValidator.isValidID(id))
        #expect(LocalApps.makeID(existing: [id]) != id)
        for other in ["local-steps", "steps", UUID().uuidString.lowercased(), "local-\(UUID().uuidString.uppercased())"] {
            #expect(!LocalApps.isLocal(other), "\(other)")
        }
    }

    @Test func theReviewListsPermissionsAndActions() throws {
        let water = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/water.miniapp.json")))
        #expect(water.permissions == [.health])
        #expect(water.actionCategories.contains(.health))
    }

    @Test func theReviewListsWhatEveryWidgetCanDoAndOpen() throws {
        let json = #"""
        {"formatVersion":2,"id":"todo","name":"Todo","symbol":"circle","tint":"blue","version":1,"dataBindings":[],
         "queries":{"todo":{"source":"reminders"}},
         "widgets":{"systemSmall":{"type":"text","text":"Site","link":"https://example.com"},
          "systemMedium":{"type":"vstack","children":[
           {"type":"symbol","name":"circle","completeReminder":"=item('todo', 1, 'id')"},
           {"type":"text","text":"Site","link":"https://example.com"}]}}}
        """#
        let app = try ManifestImport.manifest(from: Data(json.utf8))
        #expect(app.actionCategories == [.reminders])
        #expect(app.actionUses == [ManifestUse(what: "reminders.setCompleted", places: ["Medium widget"])])
        #expect(app.linkUses == [ManifestUse(what: "https://example.com", places: ["Small widget", "Medium widget"])])
    }
}
