import Foundation
import Testing

/// Answers with scripted replies and records every conversation it was sent.
final class FakeProvider: AIProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [String]
    private(set) var conversations: [AIConversation] = []
    var delay: Duration?
    var ignoresCancellation = false
    /// Thrown by the next replies, one each.
    var errors: [any Error] = []
    /// Thrown by every reply after this many.
    var failsAfter: Int?

    init(_ replies: [String]) {
        self.replies = replies
    }

    func reply(to conversation: AIConversation) async throws -> AIReply {
        if let delay {
            if ignoresCancellation {
                try? await Task.sleep(for: delay)
            } else {
                try await Task.sleep(for: delay)
            }
        }
        let text = try lock.withLock {
            conversations.append(conversation)
            if !errors.isEmpty { throw errors.removeFirst() }
            if let failsAfter, conversations.count > failsAfter { throw URLError(.notConnectedToInternet) }
            return replies.isEmpty ? "" : replies.removeFirst()
        }
        return AIReply(text: text)
    }

    func testConnection() async throws {}
}

final class FakeKeyStore: APIKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [AIProviderKind: String] = [:]

    func key(for provider: AIProviderKind) throws -> String? { lock.withLock { keys[provider] } }
    func setKey(_ key: String, for provider: AIProviderKind) throws { lock.withLock { keys[provider] = key } }
    func deleteKey(for provider: AIProviderKind) throws { lock.withLock { keys[provider] = nil } }
}

struct MiniAppGeneratorTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])
    let invalid = AIFixtures.manifestJSON.replacingOccurrences(of: "{date.now:weekday}.", with: "{weather.today}.")

    @Test func returnsAValidManifestRightAway() async throws {
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let generator = MiniAppGenerator(provider: provider, prompt: prompt)
        let manifest = try await generator.generate(MiniAppRequest(instruction: "Hallo", target: .new(existingIDs: [])))
        #expect(manifest.id == "hello")
        #expect(provider.conversations.count == 1)
        #expect(provider.conversations[0].turns == [.user("Create a new app:\nHallo")])
    }

    @Test func sendsValidationErrorsBackUntilTheManifestIsValid() async throws {
        let provider = FakeProvider([invalid, "```json\n\(AIFixtures.manifestJSON)\n```"])
        let manifest = try await MiniAppGenerator(provider: provider, prompt: prompt)
            .generate(MiniAppRequest(instruction: "Hallo", target: .new(existingIDs: [])))
        #expect(manifest.name == "Hallo")
        #expect(provider.conversations.count == 2)
        let repair = provider.conversations[1].turns
        #expect(repair.count == 3)
        guard case .repair(let feedback) = repair[2] else {
            Issue.record("no repair turn")
            return
        }
        #expect(feedback.contains("layout.text: unknown data key \"weather.today\""))
    }

    @Test func givesUpAfterTwoRepairs() async throws {
        let provider = FakeProvider([invalid, "kein JSON", invalid, AIFixtures.manifestJSON])
        await #expect(throws: AIError.invalidOutput(["layout.text: unknown data key \"weather.today\""])) {
            try await MiniAppGenerator(provider: provider, prompt: prompt)
                .generate(MiniAppRequest(instruction: "Hallo", target: .new(existingIDs: [])))
        }
        #expect(provider.conversations.count == 3)
    }

    @Test func asksForWidgets() async throws {
        let noWidgets = AIFixtures.manifestJSON.replacingOccurrences(of: "\"widgets\"", with: "\"unused\"")
        let provider = FakeProvider([noWidgets, AIFixtures.manifestJSON])
        _ = try await MiniAppGenerator(provider: provider, prompt: prompt)
            .generate(MiniAppRequest(instruction: "Hallo", target: .new(existingIDs: [])))
        #expect(provider.conversations.count == 2)
    }

    @Test func anEditKeepsTheIDAndSendsTheCurrentManifest() async throws {
        let steps = try Fixtures.stepsManifest()
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let manifest = try await MiniAppGenerator(provider: provider, prompt: prompt)
            .generate(MiniAppRequest(instruction: "Größer", current: steps, target: .replace(id: steps.id, version: steps.version)))
        #expect(manifest.id == "steps")
        #expect(manifest.version == steps.version + 1)
        guard case .user(let message) = provider.conversations[0].turns[0] else {
            Issue.record("no user turn")
            return
        }
        #expect(message.contains("\"id\" : \"steps\""))
        #expect(message.hasSuffix("Größer"))
    }

    @Test func aNewMiniAppNeverReplacesAnother() {
        var manifest = try! ManifestExtractor.manifest(from: AIFixtures.manifestJSON).get()
        manifest.version = 7
        MiniAppGenerator.apply(.new(existingIDs: ["hello", "hello-2"]), to: &manifest)
        #expect(manifest.id == "hello-3")
        #expect(manifest.version == 1)
    }

    @Test func cancellingStopsTheRequest() async throws {
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.delay = .seconds(30)
        let generator = MiniAppGenerator(provider: provider, prompt: prompt)
        let task = Task { try await generator.generate(MiniAppRequest(instruction: "Hallo", target: .new(existingIDs: []))) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func missingDataEndsTheGenerationWithAnExplanation() async throws {
        let reply = #"{"missingData": {"data": "Kalendertermine", "reason": "Die Mini-App soll den nächsten Termin zeigen.", "suggestedKey": "calendar.next.title"}}"#
        let provider = FakeProvider([reply, AIFixtures.manifestJSON])
        let generator = MiniAppGenerator(provider: provider, prompt: prompt)
        let request = MiniAppRequest(instruction: "Mein nächster Termin", target: .new(existingIDs: []))
        await #expect(throws: MissingData(data: "Kalendertermine", reason: "Die Mini-App soll den nächsten Termin zeigen.",
                                          suggestedKey: "calendar.next.title")) {
            try await generator.generate(request)
        }
        #expect(provider.conversations.count == 1)
    }

    @Test func missingDataNamesWhatIsAvailableAndPrefillsTheTask() {
        let missing = MissingData(data: "Kalendertermine", reason: "Für den nächsten Termin.", suggestedKey: "calendar.next.title")
        #expect(missing.message.hasPrefix("Orbit has no data for that yet: Kalendertermine. Für den nächsten Termin."))
        #expect(missing.message.contains("\n\nApps can show: Datum und Uhrzeit, Schritte, Schlaf"))
        #expect(missing.task(for: "Mein nächster Termin") == """
        Neue Datenbindung für Apps hinzufügen: Kalendertermine (Vorschlag: `calendar.next.title`). Für den nächsten Termin.
        Danach soll diese App möglich sein: Mein nächster Termin
        """)
        #expect(ManifestExtractor.missingData(from: #"{"missingData": {"data": " "}}"#) == nil)
        #expect(ManifestExtractor.missingData(from: AIFixtures.manifestJSON) == nil)
    }

    @Test func generationStaysOnFormatVersionOne() throws {
        let full = try AIFixtures.schema()
        #expect(full["web"] == nil && full["properties"]?["web"] != nil && full["if"] != nil)
        let prompt = MiniAppPrompt(formatDocument: try String(contentsOf: Fixtures.docURL("miniapp-format.md"), encoding: .utf8),
                                   schema: full)
        for interactive in [true, false] {
            let tool = AnthropicProvider.inputSchema(from: prompt.schema(interactive: interactive))
            for key in ["if", "then", "else"] { #expect(tool[key] == nil, "\(key)") }
            #expect(tool["properties"]?["web"] == nil)
            #expect(tool["$defs"]?["web"] == nil)
            #expect(tool["properties"]?["formatVersion"] == .object(["const": .int(1)]))
            #expect(tool["required"]?.array?.contains(.string("layout")) == true)
            let system = prompt.system(interactive: interactive)
            #expect(!system.contains("## Web apps"))
            #expect(!system.contains("bridgeVersion"))
            #expect(!system.contains("web-apps"))
            #expect(!system.contains("formatVersion 2"))
            #expect(!system.contains("revision 2.0"))
            #expect(system.contains("# App format (formatVersion 1, revision 1.2)"))
        }
        #expect(prompt.formatDocument.contains("## Components"))
    }

    @Test func webAppsAreSentBackWhenALayoutIsAsked() throws {
        let web = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-full.json")))
        #expect(MiniAppGenerator.issues(in: web, format: .layout) == ["formatVersion: must be 1; write the app as a layout"])
    }

    @Test func readOnlyRequestsGetTheActionIdsInsteadOfTheirParameters() throws {
        let prompt = MiniAppPrompt(formatDocument: try String(contentsOf: Fixtures.docURL("miniapp-format.md"), encoding: .utf8),
                                   schema: try AIFixtures.schema())
        let full = prompt.system(interactive: true)
        let slim = prompt.system(interactive: false)
        #expect(full.contains("| `health.logWater` |"))
        #expect(full.contains("\"allOf\""))
        #expect(!slim.contains("| `health.logWater` |"))
        #expect(!slim.contains("\"allOf\""))
        #expect(slim.contains("Available action ids"))
        for action in ActionCatalog.actions {
            #expect(slim.contains(action.id))
        }
        // The schema is sent compact, and the slim prompt is far smaller.
        #expect(full.contains("{\"$defs\":{"))
        #expect(slim.utf8.count + 20_000 < full.utf8.count)
        #expect(prompt.schema(interactive: false)["$defs"]?["invocation"]?["allOf"] == nil)
        #expect(prompt.schema(interactive: true)["$defs"]?["invocation"]?["allOf"] != nil)
    }

    @Test func interactiveRequestsAreRecognized() throws {
        #expect(MiniAppPrompt.isInteractive(instruction: "Ein Wasserzähler zum Eintragen", current: nil))
        #expect(MiniAppPrompt.isInteractive(instruction: "Log my coffee with a button", current: nil))
        #expect(MiniAppPrompt.isInteractive(instruction: "Erinnere mich ans Trinken", current: nil))
        #expect(!MiniAppPrompt.isInteractive(instruction: "Zeig meine Schritte und den Schlaf", current: nil))
        let water = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/water.miniapp.json")))
        #expect(MiniAppPrompt.isInteractive(instruction: "Mach es blau", current: water))
        #expect(!MiniAppPrompt.isInteractive(instruction: "Mach es blau", current: try Fixtures.stepsManifest()))
    }

    @Test func systemPromptCarriesTheDocsTheSchemaAndTheDataKeys() throws {
        let prompt = MiniAppPrompt(formatDocument: try String(contentsOf: Fixtures.docURL("miniapp-format.md"), encoding: .utf8),
                                   schema: try AIFixtures.schema())
        let system = prompt.system
        #expect(system.contains("# App format (formatVersion 1, revision 1.2)"))
        #expect(system.contains("\"$defs\""))
        for binding in DataCatalog.sourceKeys {
            #expect(system.contains("| `\(binding.key)` |"))
        }
        for type in DataCatalog.healthTypes {
            #expect(system.contains("| `\(type.id)` |"))
        }
        #expect(system.contains("report_missing_data"))
        #expect(system.contains("json"))
    }
}

/// Web apps (formatVersion 2): which requests get them, their prompt and schema, validation and the one repair round.
struct WebAppGenerationTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    static func webApp(html: String = WebAppGenerationTests.page, actions: [String]? = nil) -> String {
        var web: [String: JSONValue] = ["bridgeVersion": 1, "html": .string(html)]
        if let actions { web["actions"] = .array(actions.map(JSONValue.string)) }
        let manifest: JSONValue = [
            "formatVersion": 2, "id": "termine", "name": "Termine", "symbol": "calendar", "tint": "blue", "version": 1,
            "dataBindings": ["calendar.today.count"], "widgets": [:], "web": .object(web),
        ]
        return String(decoding: try! manifest.encoded(), as: UTF8.self)
    }

    static let page = """
    <!doctype html><html lang="de"><head><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\
    <style>body{padding:env(safe-area-inset-top) 16px}</style></head><body><ul id="list"></ul><script>
    orbit.data.get({source: 'calendar'}).then(calendar => {
      list.innerHTML = calendar.events.map(e => `<li>${e.title}</li>`).join('')
    })
    </script></body></html>
    """

    func generator(_ provider: FakeProvider, webApps: Bool = true) -> MiniAppGenerator {
        MiniAppGenerator(provider: provider, prompt: prompt, webApps: webApps)
    }

    @Test func newAppsAndDashboardsAreWebAppsAndWidgetsStayLayouts() throws {
        #expect(MiniAppPrompt.format(instruction: "Ein Dashboard für meine Termine diese Woche", current: nil) == .web)
        #expect(MiniAppPrompt.format(instruction: "Zeig meine offenen Erinnerungen", current: nil) == .web)
        #expect(MiniAppPrompt.format(instruction: "Build a habit overview app", current: nil) == .web)
        #expect(MiniAppPrompt.format(instruction: "Eine App mit Widget für meine Schritte", current: nil) == .layout)
        #expect(MiniAppPrompt.format(instruction: "Steps on my lock screen", current: nil) == .layout)
        #expect(MiniAppPrompt.format(instruction: "Für den Sperrbildschirm", current: nil) == .layout)
        #expect(MiniAppPrompt.format(instruction: "Ein Wasserzähler zum Eintragen", current: nil) == .layout)
        #expect(MiniAppPrompt.format(instruction: "Log my coffee", current: nil) == .layout)
        #expect(MiniAppPrompt.format(instruction: "Wie viel ich heute trinken soll", current: nil) == .layout)
        for instruction in ["Ein Countdown bis Weihnachten", "Zeig das Logo groß", "Meine Watchlist", "Login-Übersicht",
                            "Trinkgeld-Rechner", "Meine Einkaufsliste zum Abhaken"] {
            #expect(MiniAppPrompt.format(instruction: instruction, current: nil) == .web, "\(instruction)")
        }
        let web = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-full.json")))
        #expect(MiniAppPrompt.format(instruction: "Mach es blau", current: web) == .web)
        #expect(MiniAppPrompt.format(instruction: "Mach daraus ein Dashboard", current: try Fixtures.stepsManifest()) == .layout)
    }

    @Test func webPromptTeachesThePageAndTheBridgeWithAVersionTwoSchema() throws {
        let prompt = MiniAppPrompt(formatDocument: try String(contentsOf: Fixtures.docURL("miniapp-format.md"), encoding: .utf8),
                                   schema: try AIFixtures.schema())
        let system = prompt.system(format: .web, interactive: true)
        #expect(system.contains(MiniAppPrompt.webGuide))
        for text in ["orbit.data.get({source: 'reminders'})", "orbit.data.get({source: 'calendar', from, to})", "orbit.reminders.complete(id",
                     "orbit.calendar.create(", "Do you really want to do this?", "cancelled", "orbit.data.subscribe",
                     "orbit.theme", "orbit.close()", "orbit.haptic(style)", "https://cdn.jsdelivr.net/npm/chart.js", "localStorage", "Safari",
                     "Plain http", "--orbit-safe-top", "orbit-theme", "permission_denied",
                     "calendar.today.count", "## Web apps", "bridgeVersion"] {
            #expect(system.contains(text), "\(text)")
        }
        for text in [".orbit-list", ".orbit-row", ".orbit-card", ".orbit-button.destructive", ".orbit-input", ".orbit-checkbox",
                     ".orbit-section-header", ".orbit-empty", ".orbit-loading", "No website chrome", "# Before you finish, check",
                     "- [ ] No logo header", "bundled Agenda app", "orbit.reminders.complete(item.id"] {
            #expect(system.contains(text), "\(text)")
        }
        for text in ["# Where the data comes from", "orbit.executor.search(", "orbit.executor.call(", "reads its input schema with describe",
                     "Never invented, sample", "report_missing_data", "toLocaleString(undefined", ".orbit-split", ".orbit-grid",
                     ".orbit-switch", ".orbit-segmented", "orbit-sheet", "orbit-wide", "history.pushState", "position: sticky",
                     "go into the generator's repair round"] {
            #expect(system.contains(text), "\(text)")
        }
        #expect(!system.contains(#"toLocaleString("de-DE""#) && !system.contains(#"the locale "de-DE""#))
        let webHandOff = MiniAppPrompt.handOffRule(format: .web), layoutHandOff = MiniAppPrompt.handOffRule(format: .layout)
        #expect(webHandOff.contains("orbit.executor") && webHandOff.contains("missing data") && !webHandOff.contains("external APIs"))
        #expect(layoutHandOff.contains("external APIs") && layoutHandOff.contains("steps from Health"))
        #expect(!system.contains("## Components") && !system.contains("| `health.logWater` |"))
        #expect(system.utf8.count < 21_000)
        let tool = AnthropicProvider.inputSchema(from: prompt.schema(format: .web, interactive: true))
        for key in ["if", "then", "else"] { #expect(tool[key] == nil, "\(key)") }
        #expect(tool["properties"]?["formatVersion"] == .object(["const": .int(2)]))
        #expect(tool["properties"]?["layout"] == nil && tool["properties"]?["state"] == nil)
        #expect(tool["properties"]?["web"] != nil)
        #expect(tool["$defs"]?["web"]?["properties"]?["html"] != nil)
        #expect(tool["$defs"]?["web"]?["properties"]?["actions"] == nil)
        #expect(tool["$defs"]?["node"] == nil && tool["$defs"]?["color"] != nil && tool["$defs"]?["symbolName"] != nil)
        #expect(tool["properties"]?["widgets"]?["maxProperties"] == .int(0))
        #expect(tool["properties"]?["dataBindings"]?["items"]?["enum"] == ["calendar.today.count", "reminders.open.count"])
        let required = tool["required"]?.array ?? []
        #expect(required.contains(.string("web")) && !required.contains(.string("layout")))
        // The layout prompt is unchanged.
        #expect(prompt.system(format: .layout, interactive: true) == prompt.system(interactive: true))
        #expect(prompt.schema(format: .layout, interactive: false) == prompt.schema(interactive: false))
    }

    @Test func returnsAValidWebAppRightAway() async throws {
        let provider = FakeProvider([Self.webApp()])
        let manifest = try await generator(provider)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.formatVersion == 2)
        #expect(manifest.web?.html == Self.page)
        #expect(provider.conversations.count == 1)
        #expect(provider.conversations[0].system.contains(MiniAppPrompt.webGuide))
        #expect(provider.conversations[0].schema == prompt.schema(format: .web, interactive: false))
    }

    @Test func sendsTheValidatorErrorBackOnce() async throws {
        let provider = FakeProvider([Self.webApp(html: "<div>Termine</div>"), Self.webApp()])
        let manifest = try await generator(provider)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.page)
        #expect(provider.conversations.count == 2)
        guard case .repair(let feedback)? = provider.conversations[1].turns.last else {
            Issue.record("no repair turn")
            return
        }
        #expect(feedback.contains("web.html:"))
        #expect(feedback.contains("must be an HTML document"))
    }

    @Test func givesUpAfterOneRepair() async throws {
        let http = Self.page.replacingOccurrences(of: "</head>", with: "<script src=\"http://cdn.example/chart.js\"></script></head>")
        let provider = FakeProvider([Self.webApp(html: http), Self.webApp(html: http), Self.webApp()])
        await #expect(throws: AIError.invalidOutput(["web.html: plain http is blocked; load files over https"])) {
            try await generator(provider).generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        }
        #expect(provider.conversations.count == 2)
    }

    static let tinyPage = page.replacingOccurrences(of: "<ul id=\"list\">", with: "<ul id=\"list\" style=\"font-size: 9px\">")

    @Test func sendsDesignErrorsBackWithTheValidatorIssues() async throws {
        let http = Self.tinyPage.replacingOccurrences(of: "</head>", with: "<script src=\"http://cdn.example/chart.js\"></script></head>")
        let provider = FakeProvider([Self.webApp(html: http), Self.webApp()])
        let manifest = try await generator(provider)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.page)
        guard case .repair(let feedback)? = provider.conversations[1].turns.last else {
            Issue.record("no repair turn")
            return
        }
        #expect(feedback.contains("web.html: plain http is blocked"))
        #expect(feedback.contains("web.html: text at 9px is unreadable"))
    }

    @Test func keepsAValidPageWhenDesignErrorsOutlastTheRepair() async throws {
        let provider = FakeProvider([Self.webApp(html: Self.tinyPage), Self.webApp(html: Self.tinyPage), Self.webApp()])
        let manifest = try await generator(provider)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.tinyPage)
        #expect(provider.conversations.count == 2)
    }

    @Test func keepsAValidPageWhenTheDesignRepairReplyIsInvalid() async throws {
        let provider = FakeProvider([Self.webApp(html: Self.tinyPage), "Sorry, no JSON this time."])
        let manifest = try await generator(provider)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.tinyPage)
        #expect(provider.conversations.count == 2)
    }

    @Test func keepsAValidPageWhenTheDesignRepairRequestFails() async throws {
        let provider = FakeProvider([Self.webApp(html: Self.tinyPage)])
        provider.failsAfter = 1
        let manifest = try await generator(provider)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.tinyPage)
        #expect(provider.conversations.count == 2)
    }

    static let throwing = RenderProbeReport(viewport: RenderProbeViewport.phone.label, errors: ["TypeError: x is undefined (line 3)"])

    func probing(_ provider: FakeProvider, _ probe: FakeRenderProbe) -> MiniAppGenerator {
        var generator = generator(provider)
        generator.renderProbe = probe
        return generator
    }

    @Test func renderFailuresGoIntoTheRepairRound() async throws {
        let broken = Self.page.replacingOccurrences(of: "calendar.events", with: "calendar.missing")
        let provider = FakeProvider([Self.webApp(html: broken), Self.webApp()])
        let probe = FakeRenderProbe([.reports([Self.throwing])])
        let manifest = try await probing(provider, probe)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.page)
        #expect(probe.renders == 1)
        guard case .repair(let feedback)? = provider.conversations[1].turns.last else {
            Issue.record("no repair turn")
            return
        }
        #expect(feedback.contains("the page throws TypeError: x is undefined (line 3)"))
    }

    @Test func renderFailuresShareTheRepairWithDesignErrors() async throws {
        let provider = FakeProvider([Self.webApp(html: Self.tinyPage), Self.webApp()])
        let probe = FakeRenderProbe([.reports([Self.throwing])])
        _ = try await probing(provider, probe).generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(provider.conversations.count == 2)
        guard case .repair(let feedback)? = provider.conversations[1].turns.last else {
            Issue.record("no repair turn")
            return
        }
        #expect(feedback.contains("web.html: text at 9px is unreadable"))
        #expect(feedback.contains("the page throws TypeError"))
    }

    @Test func keepsTheFirstPageWhenTheRenderRepairReplyIsInvalid() async throws {
        let provider = FakeProvider([Self.webApp(), "Sorry, no JSON this time."])
        let probe = FakeRenderProbe([.reports([Self.throwing])])
        let manifest = try await probing(provider, probe)
            .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.page)
        #expect(provider.conversations.count == 2)
    }

    @Test func renderWarningsAndInconclusiveProbesSaveRightAway() async throws {
        let warning = RenderProbeReport(viewport: RenderProbeViewport.phone.label, problems: ["touch target 20×20 px (at least 44×44): button"])
        for behavior: FakeRenderProbe.Behavior in [.reports([warning]), .unavailable] {
            let provider = FakeProvider([Self.webApp()])
            let probe = FakeRenderProbe([behavior])
            let manifest = try await probing(provider, probe)
                .generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
            #expect(manifest.web?.html == Self.page)
            #expect(provider.conversations.count == 1)
            #expect(probe.renders == 1)
        }
    }

    @Test func aProbeThatTimesOutDoesNotHoldUpThePage() async throws {
        let provider = FakeProvider([Self.webApp()])
        var generator = probing(provider, FakeRenderProbe([.hangs]))
        generator.renderProbeTimeout = .milliseconds(50)
        let manifest = try await generator.generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(manifest.web?.html == Self.page)
        #expect(provider.conversations.count == 1)
    }

    @Test func cancellingTheBuildCancelsTheProbe() async throws {
        let provider = FakeProvider([Self.webApp()])
        let probe = FakeRenderProbe([.hangs])
        let generator = probing(provider, probe)
        let task = Task { try await generator.generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: []))) }
        while probe.renders == 0 { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func layoutsAreNotRendered() async throws {
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let probe = FakeRenderProbe([.reports([Self.throwing])])
        var generator = probing(provider, probe)
        generator.webApps = false
        _ = try await generator.generate(MiniAppRequest(instruction: "Hallo", target: .new(existingIDs: [])))
        #expect(probe.renders == 0)
    }

    @Test func designWarningsAreNotSentBack() async throws {
        let provider = FakeProvider([Self.webApp()])
        _ = try await generator(provider).generate(MiniAppRequest(instruction: "Meine Termine", target: .new(existingIDs: [])))
        #expect(MiniAppDesign.issues(inPage: Self.page).map(\.rule) == ["viewport"])
        #expect(provider.conversations.count == 1)
    }

    @Test func aLayoutReplyIsSentBackAsAWebApp() async throws {
        let provider = FakeProvider([AIFixtures.manifestJSON, Self.webApp()])
        let manifest = try await generator(provider).generate(MiniAppRequest(instruction: "Hallo", target: .new(existingIDs: [])))
        #expect(manifest.isWebApp)
        guard case .repair(let feedback)? = provider.conversations[1].turns.last else {
            Issue.record("no repair turn")
            return
        }
        #expect(feedback.contains("formatVersion: must be 2"))
    }

    @Test func withoutWebAppsEveryRequestIsALayout() async throws {
        let provider = FakeProvider([AIFixtures.manifestJSON])
        let manifest = try await generator(provider, webApps: false)
            .generate(MiniAppRequest(instruction: "Ein Dashboard", target: .new(existingIDs: [])))
        #expect(manifest.formatVersion == 1)
        #expect(!provider.conversations[0].system.contains(MiniAppPrompt.webGuide))
    }

    @Test func withoutWebAppsAWebAppIsNotEdited() async throws {
        let current = try MiniAppManifest.decode(Data(Self.webApp().utf8))
        let provider = FakeProvider([AIFixtures.manifestJSON])
        await #expect(throws: AIError.webAppOnDevice) {
            try await generator(provider, webApps: false)
                .generate(MiniAppRequest(instruction: "Mach es blau", current: current,
                                         target: .replace(id: current.id, version: current.version)))
        }
        #expect(provider.conversations.isEmpty)
    }

    @Test func pagesMayUseHttpsButNotPlainHttpOrActions() {
        let https = MiniAppWeb(html: """
        <html><head><script src="https://cdn.jsdelivr.net/npm/chart.js"></script></head><body>\
        <script>fetch('https://api.example.com/x'); localStorage.setItem('n', '1')</script></body></html>
        """)
        #expect(MiniAppGenerator.webIssues(in: https).isEmpty)
        #expect(MiniAppGenerator.webIssues(in: MiniAppWeb(html: Self.page)).isEmpty)
        let http = MiniAppWeb(html: """
        <html><body><style>div{background:url( "http://x/y.png")}</style></body></html>
        """, actions: ["health.logWater"])
        #expect(MiniAppGenerator.webIssues(in: http) == [
            "web.html: plain http is blocked; load files over https",
            "web.actions: bridge version 1 cannot run actions yet; leave actions out",
        ])
    }
}

struct APIKeyTests {
    @Test func masksStoredKeys() throws {
        let keys = FakeKeyStore()
        #expect(keys.maskedKey(for: .anthropic) == nil)
        try keys.setKey("sk-ant-api03-abcdefgh1234", for: .anthropic)
        #expect(keys.maskedKey(for: .anthropic) == "hinterlegt · …1234")
        try keys.setKey("short", for: .deepseek)
        #expect(keys.maskedKey(for: .deepseek) == "hinterlegt")
        try keys.deleteKey(for: .anthropic)
        #expect(keys.maskedKey(for: .anthropic) == nil)
        #expect(APIKeyMask.normalized("  sk-1\n") == "sk-1")
    }

    @Test func factoryNeedsAKey() throws {
        let keys = FakeKeyStore()
        let factory = AIProviderFactory(keys: keys, schema: [:])
        #expect(throws: AIError.missingKey(.anthropic)) { try factory.provider(.anthropic, model: "m") }
        try keys.setKey("sk-ds", for: .deepseek)
        let provider = try #require(try factory.provider(.deepseek, model: "deepseek-flash") as? DeepSeekProvider)
        #expect(provider.apiKey == "sk-ds")
        #expect(provider.model == "deepseek-flash")
    }

    @Test func settingsFallBackToDefaultModels() {
        let suite = "orbit-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AISettings(defaults: defaults)
        #expect(settings.provider == .anthropic)
        #expect(settings.model(for: .anthropic) == "claude-sonnet-5-5")
        #expect(settings.model(for: .deepseek) == "deepseek-flash")
        settings.provider = .deepseek
        settings.setModel(" deepseek-v4-pro ", for: .deepseek)
        #expect(settings.provider == .deepseek)
        #expect(settings.model(for: .deepseek) == "deepseek-v4-pro")
        settings.setModel("", for: .deepseek)
        #expect(settings.model(for: .deepseek) == "deepseek-flash")
    }
}

@MainActor
struct MiniAppComposerTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    func composer(_ provider: FakeProvider, original: MiniAppManifest? = nil) -> MiniAppComposer {
        MiniAppComposer(original: original, existingIDs: ["hello"]) { [prompt] in
            MiniAppGenerator(provider: provider, prompt: prompt)
        }
    }

    @Test func finishesWithTheSavedAppsID() async throws {
        let composer = composer(FakeProvider([AIFixtures.manifestJSON]))
        #expect(!composer.canSubmit)
        composer.instruction = "Begrüßung"
        let task = composer.submit()
        #expect(composer.phase == .generating)
        await task?.value
        #expect(composer.phase == .finished("hello-2"))
    }

    @Test func showsErrorsInGerman() async throws {
        let composer = MiniAppComposer(original: nil, existingIDs: []) { throw AIError.missingKey(.anthropic) }
        composer.instruction = "x"
        composer.submit()
        #expect(composer.phase == .failed(AIError.missingKey(.anthropic).errorDescription!))
        composer.back()
        #expect(composer.phase == .prompting)
        #expect(composer.instruction == "x")
    }

    @Test func missingDataShowsTheExplanationAndKeepsTheInstruction() async throws {
        let provider = FakeProvider([#"{"missingData": {"data": "Wetter", "reason": "", "suggestedKey": ""}}"#])
        let composer = composer(provider)
        composer.instruction = "Das Wetter heute"
        await composer.submit()?.value
        #expect(composer.phase == .missingData(MissingData(data: "Wetter", reason: "", suggestedKey: nil)))
        composer.back()
        #expect(composer.phase == .prompting)
        #expect(composer.instruction == "Das Wetter heute")
    }

    @Test func cancelReturnsToThePrompt() async throws {
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.delay = .seconds(30)
        let composer = composer(provider)
        composer.instruction = "Begrüßung"
        composer.submit()
        composer.cancel()
        #expect(composer.phase == .prompting)
    }

    @Test func aCancelledRunNeverReplacesTheNextOne() async throws {
        let provider = FakeProvider([AIFixtures.manifestJSON, AIFixtures.manifestJSON])
        provider.delay = .seconds(30)
        provider.ignoresCancellation = true
        let composer = composer(provider)
        composer.instruction = "Alt"
        let first = composer.submit()
        composer.cancel()
        composer.instruction = "Neu"
        let second = composer.submit()
        await first?.value
        #expect(composer.phase == .generating)
        composer.cancel()
        await second?.value
    }
}
