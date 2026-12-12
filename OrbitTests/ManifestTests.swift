import Foundation
import Testing

struct ManifestTests {
    @Test func bundledStepsManifestDecodesAndValidates() throws {
        let manifest = try Fixtures.stepsManifest()
        #expect(manifest.id == "steps")
        #expect(manifest.name == "Schritte")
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
           {"type": "text", "text": "Hallo", "style": "title", "weight": "bold", "lineLimit": 1},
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
        #expect(stack.children[1].expand == true)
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
    }

    @Test func rejectsNewerFormatVersion() {
        let json = #"{"formatVersion": 2, "id": "x", "name": "X", "symbol": "star", "tint": "blue", "version": 1, "layout": {"type": "divider"}}"#
        #expect(throws: MiniAppFormatError.unsupportedFormatVersion(2)) {
            try MiniAppManifest.decode(Data(json.utf8))
        }
    }

    @Test func rejectsInvalidColor() {
        let json = ##"{"formatVersion": 1, "id": "x", "name": "X", "symbol": "star", "tint": "#12", "version": 1, "layout": {"type": "divider"}}"##
        #expect(throws: DecodingError.self) {
            try MiniAppManifest.decode(Data(json.utf8))
        }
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

    @Test(arguments: [
        ("steps", true), ("a", true), ("step-counter-2", true),
        ("", false), ("-x", false), ("Steps", false), ("../x", false), ("a b", false),
        (String(repeating: "a", count: 65), false),
    ])
    func ids(id: String, valid: Bool) {
        #expect(MiniAppValidator.isValidID(id) == valid)
    }
}
