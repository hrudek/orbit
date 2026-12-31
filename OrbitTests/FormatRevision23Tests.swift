import Foundation
import Testing

struct FormatRevision23Tests {
    static func issues(widget: String, bindings: [String] = ["weather.symbol", "weather.condition", "weather.temperature"],
                       state: String = "") throws -> [String] {
        let json = """
        {"formatVersion": 2, "id": "w", "name": "W", "symbol": "cloud", "tint": "blue", "version": 1,
         "dataBindings": \(String(decoding: try JSONEncoder().encode(bindings), as: UTF8.self)), \(state)
         "widgets": {"systemSmall": \(widget)}}
        """
        return MiniAppValidator.issues(in: try MiniAppManifest.decode(Data(json.utf8))).map(\.description)
    }

    static func node(_ json: String) throws -> MiniAppNode {
        try JSONDecoder().decode(MiniAppNode.self, from: Data(json.utf8))
    }

    static let icons = MiniAppIconStore(url: Fixtures.docURL("icons/icons.json"))

    @Test(arguments: ["steps-ring", "calendar-agenda", "birthday-countdown", "lock-screen"])
    func theWidgetRecipesDecodeValidateAndRoundTrip(recipe: String) throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/\(recipe).miniapp.json")))
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
    }

    @Test func theCatppuccinWeatherWidgetDecodesValidatesAndRoundTrips() throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/weather.miniapp.json")))
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        guard case .zstack(let root)? = manifest.widgets.systemMedium?.content,
              case .vstack(let medium) = root.children[0].content,
              case .hstack(let strip) = medium.children[2].content,
              case .vstack(let column) = strip.children[0].content,
              case .text(let time) = column.children[0].content,
              case .zstack(let glyph) = column.children[1].content,
              case .icon(let icon) = glyph.children[0].content else {
            Issue.record("unexpected layout")
            return
        }
        #expect(strip.children.count == 11 && medium.children[2].frame?.height == 57 && medium.children[2].expand == .horizontal)
        #expect(time.size == 13 && column.children[0].fixedSize == .both && glyph.children.count == 1)
        #expect(icon.templateKey == "weather.hour1.icon" && icon.fallback == "weather.cloud" && icon.colors?["rain"] == .hex(0x74C7EC))
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
    }

    @Test func expandKeepsItsBooleanFormAndGainsAxes() throws {
        for (json, axes) in [("true", MiniAppAxes.both), ("false", .none), ("\"horizontal\"", .horizontal), ("\"vertical\"", .vertical)] {
            let node = try Self.node(#"{"type": "spacer", "expand": \#(json)}"#)
            #expect(node.expand == axes)
            let encoded = String(decoding: try JSONEncoder().encode(node), as: UTF8.self)
            #expect(encoded.contains("\"expand\":\(json)"), "\(encoded)")
        }
        #expect(MiniAppAxes.both.horizontal && MiniAppAxes.both.vertical && !MiniAppAxes.vertical.horizontal)
    }

    @Test func oldManifestsEncodeWithoutTheNewFields() throws {
        let legacy = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/weather-legacy.json")))
        let text = String(decoding: try legacy.encoded(), as: UTF8.self)
        for field in ["frame", "fixedSize", "layoutPriority", "offset", "opacity", "minScale", "monospacedDigit", "design"] {
            #expect(!text.contains("\"\(field)\""), "\(field)")
        }
        #expect(try MiniAppManifest.decode(Data(text.utf8)) == legacy)
    }

    @Test func reportsUnreadableNewOptions() throws {
        let unreadable = MiniAppValidator.unreadableMessage
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "expand": "sideways", "frame": {"maxWidth": "huge"}, "offset": 5}"#) == [
            "widgets.systemSmall.expand: \(unreadable)", "widgets.systemSmall.frame.maxWidth: \(unreadable)", "widgets.systemSmall.offset: \(unreadable)",
        ])
        #expect(try Self.issues(widget: #"{"type": "number", "value": 1, "monospacedDigit": "yes", "design": "comic"}"#) == [
            "widgets.systemSmall.monospacedDigit: \(unreadable)", "widgets.systemSmall.design: \(unreadable)",
        ])
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "sun", "weight": "heavy", "colors": {"sun": "gold"}}"#) == [
            "widgets.systemSmall.weight: \(unreadable)", "widgets.systemSmall.colors.sun: \(unreadable)",
        ])
    }

    @Test func checksRanges() throws {
        #expect(try Self.issues(widget: """
        {"type": "hstack", "spacing": -41, "layoutPriority": -11, "opacity": -0.1, "fixedSize": false,
         "frame": {"width": 2001, "maxHeight": -1}, "children": [
          {"type": "text", "text": "x", "minScale": 0.29},
          {"type": "number", "value": 1, "size": 121, "minScale": 1.5},
          {"type": "icon", "name": "sun", "size": 0},
          {"type": "shape", "shape": "rectangle", "lineWidth": -1, "cornerRadius": -2, "fill": {"colors": ["red"]}}]}
        """) == [
            "widgets.systemSmall.frame.width: must be 0 to 2000 points",
            "widgets.systemSmall.frame.maxHeight: must be 0 to 2000 points",
            "widgets.systemSmall.fixedSize: must be true, horizontal or vertical",
            "widgets.systemSmall.layoutPriority: must be -10 to 10",
            "widgets.systemSmall.opacity: must be 0 to 1",
            "widgets.systemSmall.spacing: must be -40 or more",
            "widgets.systemSmall.children[0].minScale: must be 0.3 to 1",
            "widgets.systemSmall.children[1].size: must be 6 to 120 points",
            "widgets.systemSmall.children[1].minScale: must be 0.3 to 1",
            "widgets.systemSmall.children[2].size: must be 1 to 2000 points",
            "widgets.systemSmall.children[3].fill.colors: a gradient needs 2 to 4 colors",
            "widgets.systemSmall.children[3].lineWidth: must be 0 or more",
            "widgets.systemSmall.children[3].cornerRadius: must be 0 or more",
        ])
        #expect(try Self.issues(widget: #"{"type": "hstack", "spacing": -40, "frame": {"maxWidth": "infinity", "minHeight": 0}, "children": []}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "frame": {"minWidth": 80, "maxWidth": 40, "minHeight": 20, "maxHeight": 20}}"#) == [
            "widgets.systemSmall.frame.minWidth: must not be above maxWidth",
        ])
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "frame": {"minWidth": 80, "maxWidth": "infinity", "minHeight": 30, "maxHeight": 10}}"#) == [
            "widgets.systemSmall.frame.minHeight: must not be above maxHeight",
        ])
    }

    static func nested(depth: Int) -> String {
        (1..<depth).reduce(#"{"type": "text", "text": "x"}"#) { inner, level in
            level % 2 == 0 ? #"{"type": "hstack", "children": [\#(inner)]}"# : #"{"type": "switch", "value": "weather.condition", "cases": {"a": \#(inner)}}"#
        }
    }

    @Test func limitsTheDepthAndSizeOfATreeWithAnIconShapeOrSwitch() throws {
        #expect(try Self.issues(widget: Self.nested(depth: 12)).isEmpty)
        let deep = try Self.issues(widget: Self.nested(depth: 13))
        #expect(deep.count == 1 && deep[0].hasSuffix(".cases.a: nests deeper than 12 levels; flatten the layout"))
        let start = Date()
        #expect(try Self.issues(widget: Self.nested(depth: 30)).count == 1)
        #expect(Date().timeIntervalSince(start) < 1)
        let defaults = (1..<20).reduce(#"{"type": "text", "text": "x"}"#) { inner, _ in
            #"{"type": "switch", "value": "weather.condition", "cases": {"a": {"type": "spacer"}}, "default": \#(inner)}"#
        }
        let decoded = Date()
        #expect(try Self.issues(widget: defaults).count == 1)
        #expect(Date().timeIntervalSince(decoded) < 0.1)
        func texts(_ count: Int) -> String { Array(repeating: #"{"type": "text", "text": "x"}"#, count: count).joined(separator: ",") }
        let shape = #"{"type": "shape", "shape": "circle"}"#
        #expect(try Self.issues(widget: #"{"type": "vstack", "children": [\#(shape), \#(texts(398))]}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "vstack", "children": [\#(shape), \#(texts(399))]}"#) == ["widgets.systemSmall: has more than 400 components"])
        #expect(try Self.issues(widget: #"{"type": "vstack", "children": [\#(texts(400))]}"#).isEmpty)
        let stacks = (1..<14).reduce(#"{"type": "text", "text": "x"}"#) { inner, _ in #"{"type": "vstack", "children": [\#(inner)]}"# }
        #expect(try Self.issues(widget: stacks).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "hstack", "children": [\#(stacks), \#(shape)]}"#).first?.hasSuffix("nests deeper than 12 levels; flatten the layout") == true)
        #expect(try Self.node(Self.nested(depth: 5)).allNodes.count == 5)
    }

    @Test func checksIcons() throws {
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "cloud-sun", "weight": "duotone", "fallback": "question"}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "weather.storm", "colors": {"cloud": "white", "bolt": "yellow"}}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "clowd"}"#) == [
            "widgets.systemSmall.name: unknown icon \"clowd\"; see docs/icons/icons.json",
        ])
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "weather.rain", "weight": "thin"}"#).isEmpty)
        #expect(try Self.issues(widget: ##"{"type": "icon", "name": "brand.claude", "colors": {"main": "#D97757"}}"##).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "sun", "weight": "bold"}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "weather.rain", "weight": "regular"}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "sun", "colors": {"sky": "blue"}}"#) == [
            "widgets.systemSmall.colors.sky: unknown layer role; use \(MiniAppIcons.roles.joined(separator: ", "))",
        ])
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "{weather.condition}", "fallback": "nope"}"#) == [
            "widgets.systemSmall.name: \"weather.condition\" does not hold an icon name; use an icon key such as weather.icon, weather.hour1.icon, weather.hour2.icon",
            "widgets.systemSmall.fallback: unknown icon \"nope\"; see docs/icons/icons.json",
        ])
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "x{weather.condition}"}"#) == [
            "widgets.systemSmall.name: a dynamic icon name is exactly one {key}, e.g. {weather.icon}",
        ])
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "{nope.icon}", "fallback": "{weather.symbol}"}"#) == [
            "widgets.systemSmall.name: unknown data key \"nope.icon\"",
            "widgets.systemSmall.fallback: must be a fixed icon name",
        ])
    }

    @Test func checksSwitches() throws {
        #expect(try Self.issues(widget: """
        {"type": "switch", "value": "state.mode", "cases": {"1": {"type": "text", "text": "{weather.condition}"}},
         "default": {"type": "text", "text": "{weather.high}"}}
        """, state: #""state": {"mode": {"kind": "number"}},"#) == [
            "widgets.systemSmall.default.text: \"weather.high\" is missing from dataBindings",
        ])
        #expect(try Self.issues(widget: #"{"type": "switch", "value": "{weather.condition}", "cases": {}}"#) == [
            "widgets.systemSmall.value: a data key or state.<name> without braces, e.g. weather.condition",
            "widgets.systemSmall.cases: needs at least one case",
        ])
        #expect(try Self.issues(widget: #"{"type": "switch", "value": "state.nope", "cases": {"a": {"type": "toggle", "title": "T", "state": "x"}}}"#) == [
            "widgets.systemSmall.value: \"state.nope\" is not declared in state",
            "widgets.systemSmall.cases.a.type: \"toggle\" only works in layout; widgets are read-only",
        ])
        #expect(try Self.issues(widget: #"{"type": "switch", "value": "weather.condition"}"#) == [
            "widgets.systemSmall: invalid component \"switch\": missing cases",
        ])
    }

    @Test func switchesDrawTheMatchingCase() throws {
        let node = try Self.node("""
        {"type": "vstack", "children": [{"type": "switch", "value": "weather.code", "cases": {
          "3": {"type": "text", "text": "cloudy"}, "Rain": {"type": "text", "text": "rain"}},
          "default": {"type": "text", "text": "other"}}]}
        """)
        guard case .switch(let choice) = node.children[0].content else {
            Issue.record("not a switch")
            return
        }
        func drawn(_ value: DataValue?) -> String? {
            let points = value.map { ["weather.code": DataPoint($0, updatedAt: .now)] } ?? [:]
            let context = DataContext(snapshot: DataSnapshot(points: points))
            guard case .text(let text)? = choice.selected(in: context)?.content else { return nil }
            #expect(node.visibleNodes(in: context).count == 2)
            return text.text
        }
        #expect(drawn(.number(3)) == "cloudy")
        #expect(drawn(.text("3")) == "cloudy")
        #expect(drawn(.text("Rain")) == "rain")
        #expect(drawn(.number(3.5)) == "other")
        let byNumber = MiniAppNode.Switch(value: "weather.code", cases: [:])
        func text(_ number: Double) -> String? {
            byNumber.text(in: DataContext(snapshot: DataSnapshot(points: ["weather.code": DataPoint(.number(number), updatedAt: .now)])))
        }
        #expect(text(1_000_000_000_000_000) == "1000000000000000")
        #expect(text(-0x1p53) == "-9007199254740992")
        #expect(text(-0.0) == "0")
        #expect(text(2.5) == "2.5")
        #expect(drawn(nil) == "other")
        #expect(node.allNodes.count == 5 && node.nested.map(\.path) == ["children[0]"])
        #expect(node.children[0].nested.map(\.path) == ["cases.3", "cases.Rain", "default"])
    }

    @Test func iconKeysAreCheckedLikeOtherKeys() throws {
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "{weather.icon}"}"#, bindings: ["weather.icon"]).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "icon", "name": "{weather.hour1.icon}"}"#) == [
            "widgets.systemSmall.name: \"weather.hour1.icon\" is missing from dataBindings",
        ])
    }

    @Test func dynamicIconsFallBack() {
        let context = DataContext(snapshot: DataSnapshot(points: [
            "weather.icon": DataPoint(.text("weather.rain"), updatedAt: .now),
            "weather.hour1.icon": DataPoint(.text("not-an-icon"), updatedAt: .now),
        ]))
        #expect(MiniAppNode.Icon(name: "{weather.icon}").resolvedName(in: context) == "weather.rain")
        #expect(MiniAppNode.Icon(name: "{weather.hour1.icon}", fallback: "cloud").resolvedName(in: context) == "cloud")
        #expect(MiniAppNode.Icon(name: "{weather.hour2.icon}").resolvedName(in: context) == MiniAppNode.Icon.defaultFallback)
        #expect(MiniAppIcons.weight(of: "weather.rain", requested: nil) == .fill)
        #expect(MiniAppIcons.weight(of: "sun", requested: nil) == .regular)
        #expect(MiniAppIcons.weight(of: "sun", requested: .bold) == .bold)
        #expect(MiniAppIcons.weight(of: "sun", requested: .duotone) == .regular)
        #expect(MiniAppIcons.weight(of: "weather.rain", requested: .thin) == .fill)
        #expect(MiniAppIcons.weight(of: "weather.rain", requested: .bold) == .fill)
        #expect(MiniAppIcons.weight(of: "weather.rain", requested: .regular) == .fill)
    }

    @Test func aWeatherGlyphKeepsItsInkInsideItsSquareUnlessItMatchesTheSymbol() throws {
        for name in MiniAppIcons.glyphNames.sorted() {
            let points = (Self.icons.layers(name, weight: .fill) ?? []).flatMap(\.path).compactMap { element -> MiniAppPathElement.Point? in
                switch element {
                case .move(let point), .line(let point), .quad(let point, _), .cubic(let point, _, _): point
                case .close: nil
                }
            }
            let scale = MiniAppIcons.squareScales[name] ?? 1
            let shrunk = points.flatMap { [128 + ($0.x - 128) * scale, 128 + ($0.y - 128) * scale] }
            #expect(!shrunk.isEmpty && shrunk.allSatisfy { (-0.5...256.5).contains($0) }, "\(name)")
        }
        #expect(MiniAppIcons.squareScales["weather.partly-day"].map { $0 < 0.75 } == true)
        let icon = { (json: String) throws in try JSONDecoder().decode(MiniAppNode.self, from: Data(json.utf8)) }
        guard case .icon(let matched) = try icon(#"{"type": "icon", "name": "weather.cloud", "matchSymbol": true}"#).content,
              case .icon(let plain) = try icon(#"{"type": "icon", "name": "weather.cloud"}"#).content else {
            Issue.record("not an icon")
            return
        }
        #expect(matched.matchSymbol == true && plain.matchSymbol == nil)
        #expect(try icon(#"{"type": "icon", "name": "weather.cloud", "matchSymbol": "yes"}"#).unreadable == ["matchSymbol"])
    }

    @Test func theIconsFileHasEveryListedIconAndEveryPathParses() throws {
        let names = Self.icons.names
        #expect(Set(names) == MiniAppIcons.phosphorNames.union(MiniAppIcons.glyphNames))
        #expect(MiniAppIcons.phosphorNames.count > 1500 && MiniAppIcons.glyphNames.count == 19)
        for name in names {
            let bounds = MiniAppIcons.glyphNames.contains(name) ? -64.0...320.0 : -1.0...257.0
            for weight in MiniAppIcons.weights(of: name) {
                let layers = Self.icons.layers(name, weight: weight) ?? []
                #expect(!layers.isEmpty, "\(name) \(weight)")
                for layer in layers {
                    #expect(MiniAppIcons.roles.contains(layer.role), "\(name) \(layer.role)")
                    let points = layer.path.compactMap { element -> MiniAppPathElement.Point? in
                        switch element {
                        case .move(let point), .line(let point), .quad(let point, _), .cubic(let point, _, _): point
                        case .close: nil
                        }
                    }
                    #expect(points.allSatisfy { bounds.contains($0.x) && bounds.contains($0.y) }, "\(name) \(weight)")
                }
            }
        }
        #expect(MiniAppIcons.weights(of: "cloud-sun") == [.regular, .fill, .bold])
        #expect(Self.icons.layers("cloud-sun", weight: .duotone) == nil)
        #expect(Self.icons.layers("weather.partly-day", weight: .fill)?.map(\.role) == ["sun", "cloud"])
        #expect(Self.icons.layers("weather.rain", weight: .regular) == nil)
        for brand in ["brand.anthropic", "brand.claude", "brand.cursor", "brand.deepseek", "brand.gemini", "brand.grok", "brand.openai"] {
            #expect(MiniAppIcons.weights(of: brand) == [.fill], "\(brand)")
            #expect(Self.icons.layers(brand, weight: .fill)?.map(\.role) == ["main"], "\(brand)")
        }
        #expect(Self.icons.layers("brand.openai", weight: .fill) == Self.icons.layers("open-ai-logo", weight: .fill))
        #expect(Self.icons.layers("no-such-icon", weight: .regular) == nil)
    }

    @Test func parsesSVGPathData() throws {
        typealias Point = MiniAppPathElement.Point
        #expect(try MiniAppPathElement.parse("M10,20h5v-5l-5,0zm1 1 2 2") == [
            .move(Point(10, 20)), .line(Point(15, 20)), .line(Point(15, 15)), .line(Point(10, 15)), .close,
            .move(Point(11, 21)), .line(Point(13, 23)),
        ])
        #expect(try MiniAppPathElement.parse("M0 0c1 2 3 4 5 6s1 1 2 2") == [
            .move(Point(0, 0)), .cubic(Point(5, 6), control1: Point(1, 2), control2: Point(3, 4)),
            .cubic(Point(7, 8), control1: Point(7, 8), control2: Point(6, 7)),
        ])
        #expect(try MiniAppPathElement.parse("M0 0Q1 1 2 0T4 0") == [
            .move(Point(0, 0)), .quad(Point(2, 0), control: Point(1, 1)), .quad(Point(4, 0), control: Point(3, -1)),
        ])
        let arc = try MiniAppPathElement.parse("M0 0a5 5 0 1010 0")
        #expect(arc.count == 3 && arc.last.map { if case .cubic(let end, _, _) = $0 { end == Point(10, 0) } else { false } } == true)
        let tiny = try MiniAppPathElement.parse("M1e1 .5.5.5")
        #expect(tiny == [.move(Point(10, 0.5)), .line(Point(0.5, 0.5))])
        #expect(throws: MiniAppPathElement.ParseError.self) { try MiniAppPathElement.parse("M0 0 X1 1") }
        #expect(throws: MiniAppPathElement.ParseError.self) { try MiniAppPathElement.parse("10 10") }
    }
}
