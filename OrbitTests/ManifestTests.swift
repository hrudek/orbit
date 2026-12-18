import Foundation
import Testing

struct ManifestTests {
    @Test func stepsExampleDecodesAndValidates() throws {
        let manifest = try Fixtures.stepsManifest()
        #expect(manifest.id == "steps")
        #expect(manifest.name == "Steps")
        #expect(manifest.tint == .named(.green))
        #expect(manifest.widgets.families == [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        #expect(MiniAppValidator.issues(in: manifest) == [])
    }

    @Test func encodingRoundTrips() throws {
        let manifest = try Fixtures.stepsManifest()
        let decoded = try MiniAppManifest.decode(manifest.encoded())
        #expect(decoded == manifest)
    }

    @Test func decodesEveryComponentType() throws {
        let json = """
        {"formatVersion": 1, "id": "demo", "name": "Demo", "symbol": "star", "tint": "#FF8800", "version": 2,
         "dataBindings": ["health.steps.today"],
         "layout": {"type": "vstack", "spacing": 4, "alignment": "leading", "padding": 8, "color": "secondary", "children": [
           {"type": "hstack", "children": []},
           {"type": "zstack", "expand": true, "children": []},
           {"type": "text", "text": "Hello", "style": "title", "weight": "bold", "lineLimit": 1},
           {"type": "number", "value": "health.steps.today", "format": "decimal"},
           {"type": "ring", "value": 3, "goal": 4, "lineWidth": 6, "size": 40},
           {"type": "gauge", "value": "health.steps.today", "goal": 100, "text": "x", "symbol": "star"},
           {"type": "progress", "value": 0.5, "goal": 1},
           {"type": "symbol", "name": "star.fill", "size": 20},
           {"type": "spacer", "minLength": 2},
           {"type": "divider"}
         ]}}
        """
        let manifest = try MiniAppManifest.decode(Data(json.utf8))
        #expect(manifest.tint == .hex(0xFF8800))
        #expect(manifest.widgets.families.isEmpty)
        #expect(manifest.layout.padding == 8)
        #expect(manifest.layout.color == .named(.secondary))
        guard case .vstack(let stack) = manifest.layout.content else {
            Issue.record("root is not a vstack")
            return
        }
        #expect(stack.alignment == .leading)
        #expect(stack.children.map(\.content.type) == [
            "hstack", "zstack", "text", "number", "ring", "gauge", "progress", "symbol", "spacer", "divider",
        ])
        #expect(stack.children[1].expand == .both)
        #expect(stack.children[3].content == .number(.init(value: .binding("health.steps.today"), format: .decimal)))
        #expect(stack.children[4].content == .ring(.init(value: .constant(3), goal: .constant(4), lineWidth: 6, size: 40)))
        #expect(MiniAppValidator.issues(in: manifest) == [])
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
    }

    @Test func widgetFamiliesFallBackToSmallerHomeScreenLayouts() throws {
        let widgets = try Fixtures.stepsManifest().widgets
        #expect(widgets.layout(for: .systemLarge) == widgets.systemMedium)
        #expect(widgets.layout(for: .accessoryInline) == widgets.accessoryInline)
        let smallOnly = MiniAppWidgets(systemSmall: widgets.systemSmall)
        #expect(smallOnly.layout(for: .systemMedium) == widgets.systemSmall)
        #expect(smallOnly.layout(for: .accessoryCircular) == nil)
        #expect(widgets.layout(for: .systemExtraLargePortrait) == widgets.systemMedium)
        #expect(smallOnly.layout(for: .systemExtraLargePortrait) == widgets.systemSmall)
    }

    @Test func extraLargePortraitWidgetRoundTrips() throws {
        let json = #"{"systemSmall": {"type": "text", "text": "S"}, "systemExtraLargePortrait": {"type": "text", "text": "XL"}}"#
        let widgets = try JSONDecoder().decode(MiniAppWidgets.self, from: Data(json.utf8))
        #expect(widgets.families == [.systemSmall, .systemExtraLargePortrait])
        #expect(widgets.layout(for: .systemExtraLargePortrait) == widgets.systemExtraLargePortrait)
        #expect(widgets.layout(for: .systemLarge) == widgets.systemSmall)
        #expect(try JSONDecoder().decode(MiniAppWidgets.self, from: JSONEncoder().encode(widgets)) == widgets)
    }

    @Test func rejectsNewerFormatVersion() {
        let json = #"{"formatVersion": 3, "id": "x", "name": "X", "symbol": "star", "tint": "blue", "version": 1, "layout": {"type": "divider"}}"#
        #expect(throws: MiniAppFormatError.unsupportedFormatVersion(3)) {
            try MiniAppManifest.decode(Data(json.utf8))
        }
    }

    @Test func parsesColors() throws {
        #expect(try MiniAppColor(string: "#00ff7F") == .hex(0x00FF7F))
        #expect(try MiniAppColor(string: "teal") == .named(.teal))
        #expect(throws: MiniAppFormatError.invalidColor("#12")) { try MiniAppColor(string: "#12") }
    }

    @Test func validatorReportsWhatTheDecoderAccepts() throws {
        let json = """
        {"formatVersion": 1, "id": "Bad/ID", "name": " ", "symbol": "star", "tint": "blue", "version": 1,
         "dataBindings": ["health.steps.today", "weather.now"],
         "layout": {"type": "vstack", "children": [
           {"type": "chart"},
           {"type": "text", "text": "{health.steps.goal} {oops"},
           {"type": "text", "text": "{health.steps.today:fancy}"},
           {"type": "ring", "value": "health.steps.updated", "goal": 1}
         ]},
         "widgets": {"systemSmall": {"type": "text", "text": "{health.steps.progress}"}}}
        """
        let manifest = try MiniAppManifest.decode(Data(json.utf8))
        let issues = MiniAppValidator.issues(in: manifest).map(\.description)
        #expect(issues == [
            "id: must match ^[a-z0-9][a-z0-9-]{0,63}$",
            "name: must not be empty",
            "dataBindings[1]: unknown data key \"weather.now\"",
            "layout.children[0].type: unknown component type \"chart\"",
            "layout.children[1].text: invalid template: unclosedPlaceholder",
            "layout.children[2].text: invalid template: unknownFormat(\"fancy\")",
            "layout.children[3].value: \"health.steps.updated\" is missing from dataBindings",
            "layout.children[3].value: \"health.steps.updated\" is not a number",
            "widgets.systemSmall.text: \"health.steps.progress\" is missing from dataBindings",
        ])
    }

    @Test func theSleepExampleIsValid() throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/sleep.miniapp.json")))
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        #expect(manifest.widgets.families == [.systemSmall, .accessoryRectangular, .accessoryInline])
    }

    @Test func validatorAcceptsHealthKeysOfEveryKind() throws {
        let json = """
        {"formatVersion": 1, "id": "x", "name": "X", "symbol": "star", "tint": "blue", "version": 1,
         "dataBindings": ["health.restingHeartRate.latest", "health.dietaryWater.today", "health.mindfulSession.durationToday",
                          "health.workout.last.type", "health.activity.move", "health.activity.moveGoal"],
         "layout": {"type": "vstack", "children": [
           {"type": "text", "text": "{health.restingHeartRate.latest:unit} · {health.workout.last.type}"},
           {"type": "number", "value": "health.mindfulSession.durationToday", "format": "duration"},
           {"type": "ring", "value": "health.activity.move", "goal": "health.activity.moveGoal"},
           {"type": "progress", "value": "health.dietaryWater.today", "goal": 2000}
         ]}}
        """
        #expect(MiniAppValidator.issues(in: try MiniAppManifest.decode(Data(json.utf8))).isEmpty)
        let text = json.replacingOccurrences(of: #""value": "health.mindfulSession.durationToday""#, with: #""value": "health.workout.last.type""#)
        #expect(MiniAppValidator.issues(in: try MiniAppManifest.decode(Data(text.utf8))).map(\.description)
            == ["layout.children[1].value: \"health.workout.last.type\" is not a number"])
    }

    @Test(arguments: [
        (#"{"type": "number", "value": "date.now"}"#, "layout.value: \"date.now\" is not a number"),
        (#"{"type": "text", "text": "{health.heartRate.today}"}"#, "layout.text: unknown data key \"health.heartRate.today\""),
        (#"{"type": "text", "text": "x", "lineLimit": 0}"#, "layout.lineLimit: must be 1 or more"),
        (#"{"type": "ring", "value": 1, "goal": 2, "size": -5}"#, "layout.size: must be 0 or more"),
    ])
    func validatorMatchesSchemaRanges(layout: String, issue: String) throws {
        let json = """
        {"formatVersion": 1, "id": "x", "name": "X", "symbol": "star", "tint": "blue", "version": 1,
         "dataBindings": [], "layout": \(layout)}
        """
        let manifest = try MiniAppManifest.decode(Data(json.utf8))
        #expect(MiniAppValidator.issues(in: manifest).map(\.description) == [issue])
    }

    @Test func unreadableOptionsAndBrokenComponentsKeepTheMiniApp() throws {
        let json = """
        {"formatVersion": 1, "id": "x", "name": "X", "symbol": "star", "tint": "nope", "version": 1,
         "summary": 3, "dataBindings": "health.steps.today",
         "layout": {"type": "vstack", "spacing": "wide", "alignment": "middle", "color": "chartreuse", "children": [
           {"type": "text", "text": "Hello", "style": "huge", "weight": "hairline", "lineLimit": "two"},
           {"type": "number", "value": 3, "format": "fancy"},
           {"type": "sparkline", "values": [1, 2]},
           {"type": "text", "style": "body"},
           {"text": "no type"},
           "not an object"
         ]},
         "widgets": {"systemSmall": {"type": "symbol", "name": "star", "style": "giant"}, "systemMedium": 5}}
        """
        let manifest = try MiniAppManifest.decode(Data(json.utf8))
        #expect(manifest.tint == .named(.tint))
        #expect(manifest.summary == nil)
        #expect(manifest.dataBindings == [])
        #expect(manifest.layout.color == nil)
        guard case .vstack(let stack) = manifest.layout.content else {
            Issue.record("root is not a vstack")
            return
        }
        #expect(stack.spacing == nil && stack.alignment == nil)
        #expect(stack.children.map(\.content) == [
            .text(.init(text: "Hello")),
            .number(.init(value: .constant(3))),
            .unknown("sparkline"),
            .invalid(type: "text", reason: "missing text"),
            .invalid(type: "", reason: "missing type"),
            .invalid(type: "", reason: "not an object"),
        ])
        #expect(manifest.widgets.systemSmall?.content == .symbol(.init(name: "star")))
        #expect(manifest.widgets.systemMedium?.content == .invalid(type: "", reason: "not an object"))
        #expect(MiniAppValidator.issues(in: manifest).map(\.description) == [
            "layout.children[2].type: unknown component type \"sparkline\"",
            "layout.children[3]: invalid component \"text\": missing text",
            "layout.children[4]: invalid component \"\": missing type",
            "layout.children[5]: invalid component \"\": not an object",
            "widgets.systemMedium: invalid component \"\": not an object",
        ])
    }

    @Test(arguments: [
        ("steps", true), ("a", true), ("step-counter-2", true),
        ("", false), ("-x", false), ("Steps", false), ("../x", false), ("a b", false),
        (String(repeating: "a", count: 65), false),
    ])
    func ids(id: String, valid: Bool) {
        #expect(MiniAppValidator.isValidID(id) == valid)
    }
}
