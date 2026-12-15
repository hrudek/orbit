import Foundation
import Testing

/// Widget-only items: formatVersion 2 without web and layout.
struct WidgetOnlyTests {
    static func fixture(_ name: String = "v2-widget-only.json") throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/\(name)")))
    }

    static let widgetJSON = """
    {"formatVersion": 2, "id": "steps-widget", "name": "Schritte", "symbol": "figure.walk", "tint": "green", "version": 1,
     "dataBindings": ["health.steps.today"],
     "widgets": {"systemSmall": {"type": "number", "value": "health.steps.today", "format": "number"}}}
    """

    @Test func decodesAndEncodesWithoutWebAndLayout() throws {
        let manifest = try Self.fixture()
        #expect(manifest.isWidgetOnly && !manifest.isWebApp)
        #expect(manifest.layout == .empty)
        #expect(manifest.widgets.families == [.systemSmall])
        let json = try JSONValue.decode(manifest.encoded())
        #expect(json["layout"] == nil && json["web"] == nil)
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
        #expect(!(try Fixtures.stepsManifest()).isWidgetOnly)
        #expect(!(try Self.fixture("v2-web-minimal.json")).isWidgetOnly)
    }

    @Test func validatorNeedsAWidgetAndNoLayout() throws {
        #expect(MiniAppValidator.issues(in: try Self.fixture()).isEmpty)
        #expect(MiniAppValidator.issues(in: try Self.fixture("v2-widget-only-no-widgets.json")).map(\.path) == ["widgets"])
        #expect(MiniAppValidator.issues(in: try Self.fixture("v2-missing-web.json")).first?.path == "web")
    }

    @Test func watchGetsWidgetOnlyItemsForComplications() throws {
        let widget = try Self.fixture()
        let steps = try Fixtures.stepsManifest()
        let payload = WatchPayload(miniApps: [widget, steps], snapshot: DataSnapshot())
        #expect(payload.miniApps.map(\.id) == [widget.id, steps.id])
        let restored = try #require(WatchPayload(context: try payload.context()))
        #expect(restored.miniApps.first?.isWidgetOnly == true)
    }

    @Test func widgetPickerOffersWidgetOnlyItems() throws {
        let widget = try Self.fixture()
        #expect(MiniAppPicker.candidates([widget]).map(\.id) == [widget.id])
    }

    @Test func launcherPutsWidgetOnlyItemsInTheirOwnSection() throws {
        let widget = try Self.fixture()
        let steps = try Fixtures.stepsManifest()
        let link = AppShortcut(id: "spotify", name: "Spotify", target: .url("spotify://"))
        let all = LauncherApp.all(miniApps: [widget, steps], shortcuts: [link])
        let sections = LauncherSections(all)
        #expect(sections.apps.map(\.id) == all.filter { !$0.isWidgetOnly }.map(\.id))
        #expect(sections.apps.contains(.shortcut(link)) && sections.apps.contains(.miniApp(steps)))
        #expect(sections.widgets == [.miniApp(widget)])
        #expect(sections.all.count == 3)
        let found = LauncherSections(all, query: widget.name)
        #expect(found.widgets == [.miniApp(widget)] && !found.apps.contains(.miniApp(steps)))
        let none = LauncherSections(all, query: "Spotify")
        #expect(none.apps == [.shortcut(link)] && none.widgets.isEmpty)
        #expect(LauncherSections(all, query: "  ").all.count == 3)
    }

    @Test func widgetRequestsBecomeWidgetOnly() throws {
        for text in ["Baue mir ein Widget", "baue mir ein Widget für meine Schritte", "Make a widget showing my sleep",
                     "Ein Lockscreen-Widget für Schritte", "Zwei Widgets für meinen Schlaf", "Ein Schrittwidget",
                     "Ein Widget für die Apple Watch"] {
            #expect(MiniAppPrompt.format(instruction: text, current: nil) == .widget, "\(text)")
        }
        for text in ["Eine App mit Widget für Schritte", "App mit Widget", "Widget für meine App", "Schritte-App mit Widget",
                     "an app and a widget for water", "Steps on my lock screen", "Ein Widget, mit dem ich meine Gläser Wasser zähle",
                     "Wasser-Tracker mit Widget", "a widget to log my water intake", "Ein Widget für meine Wetterapp",
                     "Ein Widget und eine Webapp", "Ein Widget und ein Dashboard", "Ein Widget zum Abhaken"] {
            #expect(MiniAppPrompt.format(instruction: text, current: nil) == .layout, "\(text)")
        }
        let widget = try Self.fixture()
        #expect(MiniAppPrompt.format(instruction: "Mach es blau", current: widget) == .widget)
        #expect(MiniAppPrompt.format(instruction: "Mach daraus eine App zum Eintragen", current: widget) == .layout)
        #expect(MiniAppPrompt.format(instruction: "Mach daraus eine Webapp", current: widget) == .layout)
    }

    @Test func widgetRequestsStayInOrbit() {
        for text in ["Baue mir ein Widget", "Ein Widget mit Daten aus der API"] {
            let decision = BuildRouter.decide(instruction: text, editing: nil, editedAppBuiltByAgent: false, agentAvailable: true)
            #expect(decision == BuildDecision(route: .orbit, reason: .simple), "\(text)")
        }
    }

    @Test func widgetPromptAndSchemaLeaveOutTheApp() throws {
        let prompt = MiniAppPrompt(formatDocument: try String(contentsOf: Fixtures.docURL("miniapp-format.md"), encoding: .utf8),
                                   schema: try AIFixtures.schema())
        let system = prompt.system(format: .widget, interactive: true)
        #expect(system.contains("## Widget-only items") && system.contains("## Components"))
        #expect(!system.contains("## Web apps") && !system.contains("bridgeVersion"))
        #expect(!prompt.system(interactive: true).contains("## Widget-only items"))
        #expect(!prompt.webSystem.contains("## Widget-only items"))
        let tool = AnthropicProvider.inputSchema(from: prompt.schema(format: .widget, interactive: true))
        #expect(tool["properties"]?["formatVersion"] == .object(["const": .int(2)]))
        #expect(tool["properties"]?["layout"] == nil && tool["properties"]?["state"] == nil && tool["properties"]?["web"] == nil)
        #expect(tool["properties"]?["widgets"]?["minProperties"] == .int(1))
        #expect(tool["$defs"]?["node"] != nil)
        let required = tool["required"]?.array ?? []
        #expect(required.contains(.string("widgets")) && !required.contains(.string("layout")))
    }

    @Test func generatesAWidgetOnlyItemWithoutHandOff() async throws {
        let provider = FakeProvider([Self.widgetJSON])
        let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])
        var request = MiniAppRequest(instruction: "Baue mir ein Widget mit meinen Schritten", target: .new(existingIDs: []))
        request.allowsHandOff = true
        let manifest = try await MiniAppGenerator(provider: provider, prompt: prompt, webApps: true).generate(request)
        #expect(manifest.isWidgetOnly && manifest.widgets.families == [.systemSmall])
        #expect(provider.conversations[0].system == prompt.widgetSystem)
        #expect(provider.conversations[0].schema == prompt.widgetSchema)
        #expect(provider.conversations[0].turns == [.user("Create a new widget:\n\(request.instruction)")])
    }

    @Test func aWebAppAnsweredWithoutWebIsRepairedNotSavedAsWidget() throws {
        let widget = try Self.fixture()
        #expect(MiniAppGenerator.issues(in: widget, format: .web) == ["web: required; write the app as a web app in web.html"])
        #expect(MiniAppGenerator.issues(in: try Self.fixture("v2-widget-only-no-widgets.json"), format: .web).first?.hasPrefix("web:") == true)
        #expect(MiniAppGenerator.issues(in: widget, format: .widget).isEmpty)
    }

    @Test func aWidgetRequestAnsweredWithAnAppIsRepaired() throws {
        let app = try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8))
        #expect(MiniAppGenerator.issues(in: app, format: .widget).first?.hasPrefix("formatVersion: must be 2") == true)
    }

    @Test func widgetOnlyItemsAreNeverPinned() throws {
        let widget = try Self.fixture()
        let steps = try Fixtures.stepsManifest()
        var pins = AppPins(dock: [.miniApp(widget.id), .miniApp(steps.id)], sidebar: [.miniApp(widget.id)])
        #expect(pins.apps(.dock, miniApps: [widget, steps], shortcuts: []) == [.miniApp(steps)])
        #expect(pins.apps(.sidebar, miniApps: [widget, steps], shortcuts: []).isEmpty)
        #expect(pins.miniApps(.dock, from: [widget, steps]).map(\.id) == [steps.id])
        pins.removeWidgetOnly([widget, steps])
        #expect(pins == AppPins(dock: [.miniApp(steps.id)], sidebar: []))
        #expect(throws: PinError.widgetOnly) { try pins.pin(.miniApp(widget.id), to: .sidebar, miniApps: [widget, steps]) }
        #expect(pins.sidebar.isEmpty)
        try pins.pin(.miniApp(steps.id), to: .sidebar, miniApps: [widget, steps])
        #expect(pins.sidebar == [.miniApp(steps.id)])
    }
}
