import Foundation
import Testing

struct FormatRevision22Tests {
    static func weather() throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/weather.miniapp.json")))
    }

    static func legacyWeather() throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/weather-legacy.json")))
    }

    static func issues(widget: String, bindings: [String] = ["weather.symbol", "weather.condition"], state: String = "") throws -> [String] {
        let json = """
        {"formatVersion": 2, "id": "w", "name": "W", "symbol": "cloud", "tint": "blue", "version": 1,
         "dataBindings": \(String(decoding: try JSONEncoder().encode(bindings), as: UTF8.self)), \(state)
         "widgets": {"systemSmall": \(widget)}}
        """
        return MiniAppValidator.issues(in: try MiniAppManifest.decode(Data(json.utf8))).map(\.description)
    }

    @Test func theWeatherWidgetDecodesValidatesAndRoundTrips() throws {
        let manifest = try Self.weather()
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        #expect(manifest.widgets.background == .color(.hex(0x1E1E2E)))
        guard case .zstack(let root)? = manifest.widgets.systemMedium?.content,
              case .vstack(let medium) = root.children[0].content,
              case .hstack(let top) = medium.children[0].content,
              case .vstack(let now) = top.children[0].content,
              case .text(let temperature) = now.children[1].content,
              case .zstack(let inlineRoot)? = manifest.widgets.accessoryInline?.content,
              case .hstack(let inline) = inlineRoot.children[0].content,
              case .symbol(let symbol) = inline.children[0].content else {
            Issue.record("unexpected layout")
            return
        }
        #expect(root.children.map { $0.when?.source } == ["=has('weather.temperature')", "=not has('weather.temperature')"])
        #expect(temperature.size == 28 && temperature.weight == .regular)
        #expect(symbol.templateKey == "weather.symbol" && symbol.fallback == "cloud")
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
    }

    @Test func theLegacyWeatherWidgetDecodesValidatesAndRoundTrips() throws {
        let manifest = try Self.legacyWeather()
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        #expect(manifest.widgets.background == .gradient(.init(colors: [.hex(0x1E1E2E), .hex(0x181825)], direction: .vertical)))
        guard case .vstack(let medium)? = manifest.widgets.systemMedium?.content,
              case .hstack(let top) = medium.children[0].content,
              case .vstack(let now) = top.children[0].content,
              case .text(let temperature) = now.children[1].content,
              case .vstack(let condition) = top.children[2].content,
              case .symbol(let symbol) = condition.children[0].content else {
            Issue.record("unexpected layout")
            return
        }
        #expect(temperature.size == 42 && temperature.weight == .thin)
        #expect(symbol.templateKey == "weather.symbol" && symbol.renderingMode == .multicolor && symbol.fallback == "cloud")
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
    }

    @Test func oldManifestsEncodeWithoutTheNewFields() throws {
        let steps = try Fixtures.stepsManifest()
        let text = String(decoding: try steps.encoded(), as: UTF8.self)
        for field in ["background", "renderingMode", "fallback", "cornerRadius", "colors"] {
            #expect(!text.contains("\"\(field)\""), "\(field)")
        }
        #expect(try MiniAppManifest.decode(Data(text.utf8)) == steps)
    }

    @Test func acceptsTheNewOptions() throws {
        #expect(try Self.issues(widget: """
        {"type": "hstack", "background": "#313244", "cornerRadius": 12, "children": [
          {"type": "symbol", "name": "{weather.symbol}", "renderingMode": "palette", "colors": ["white", "#FFD60A", "tint"]},
          {"type": "symbol", "name": "sun.max.fill", "renderingMode": "hierarchical"},
          {"type": "text", "text": "{weather.condition}", "size": 6, "weight": "ultraLight"},
          {"type": "text", "text": "x", "size": 120, "weight": "light"}]}
        """).isEmpty)
    }

    @Test func weatherIconsAreTextBindingsDistinctFromSFSymbols() throws {
        let keys = ["weather.icon"] + (1...6).map { "weather.hour\($0).icon" }
        for key in keys {
            let binding = try #require(DataCatalog.binding(for: key))
            #expect(binding.kind == .text && binding.isIconName && !binding.isSymbolName)
            #expect(binding.source == .system(.weather))
        }
        let issues = try Self.issues(widget: #"{"type":"symbol","name":"{weather.icon}"}"#, bindings: keys)
        #expect(issues.first?.contains("does not hold an SF Symbol name") == true)
    }

    @Test func rejectsSymbolTemplatesOnOtherKeys() throws {
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "{weather.condition}"}"#) == [
            "widgets.systemSmall.name: \"weather.condition\" does not hold an SF Symbol name; use a symbol key such as weather.symbol, weather.hour1.symbol, weather.hour2.symbol",
        ])
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "{state.icon}"}"#, state: #""state": {"icon": {"kind": "text"}},"#)
            .map { $0.hasPrefix("widgets.systemSmall.name: \"state.icon\" does not hold") } == [true])
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "{weather.hour1.symbol}"}"#) == [
            "widgets.systemSmall.name: \"weather.hour1.symbol\" is missing from dataBindings",
        ])
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "{nope.symbol}"}"#) == [
            "widgets.systemSmall.name: unknown data key \"nope.symbol\"",
        ])
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "cloud.{weather.symbol}"}"#) == [
            "widgets.systemSmall.name: a dynamic symbol name is exactly one {key}, e.g. {weather.symbol}",
        ])
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "{weather.symbol}", "fallback": "{weather.symbol}"}"#) == [
            "widgets.systemSmall.fallback: must be a fixed SF Symbol name",
        ])
    }

    @Test func rejectsBadPalettesBackgroundsAndSizes() throws {
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "cloud", "renderingMode": "palette"}"#) == [
            "widgets.systemSmall: renderingMode palette needs colors (1 to 3)",
        ])
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "cloud", "colors": ["red", "green", "blue", "pink"]}"#) == [
            "widgets.systemSmall.colors: at most 3 colors",
        ])
        #expect(try Self.issues(widget: ##"{"type": "symbol", "name": "cloud", "renderingMode": "palette", "colors": ["#12345"]}"##) == [
            "widgets.systemSmall.colors[0]: \(MiniAppValidator.unreadableMessage)",
            "widgets.systemSmall: renderingMode palette needs colors (1 to 3)",
        ])
        #expect(try Self.issues(widget: ##"{"type": "vstack", "background": {"colors": ["#1E1E2E"]}, "children": []}"##) == [
            "widgets.systemSmall.background.colors: a gradient needs 2 to 4 colors",
        ])
        #expect(try Self.issues(widget: #"{"type": "vstack", "background": {"colors": ["red", "blue"], "direction": "up"}, "children": []}"#) == [
            "widgets.systemSmall.background.direction: \(MiniAppValidator.unreadableMessage)",
        ])
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "size": 5.5}"#) == ["widgets.systemSmall.size: must be 6 to 120 points"])
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "size": "big"}"#) == [
            "widgets.systemSmall.size: \(MiniAppValidator.unreadableMessage)",
        ])
    }

    @Test func dynamicSymbolsFallBack() {
        let snapshot = DataSnapshot(points: [
            "weather.symbol": DataPoint(.text("cloud.rain.fill"), updatedAt: .now),
            "weather.hour1.symbol": DataPoint(.text("not.a.symbol"), updatedAt: .now),
        ])
        let context = DataContext(snapshot: snapshot)
        let known: Set<String> = ["cloud.rain.fill", "cloud"]
        func name(_ symbol: MiniAppNode.Symbol) -> String { symbol.resolvedName(in: context, isSymbol: known.contains) }
        #expect(name(.init(name: "{weather.symbol}")) == "cloud.rain.fill")
        #expect(name(.init(name: "{weather.hour1.symbol}", fallback: "cloud")) == "cloud")
        #expect(name(.init(name: "{weather.hour2.symbol}")) == MiniAppNode.Symbol.defaultFallback)
        #expect(name(.init(name: "custom.symbol")) == "custom.symbol")
    }

    @Test func theRemovedWallpaperBackgroundReadsAsItsFallback() throws {
        func manifest(_ background: String) throws -> MiniAppManifest {
            try MiniAppManifest.decode(Data("""
            {"formatVersion": 2, "id": "w", "name": "W", "symbol": "cloud", "tint": "blue", "version": 1, "dataBindings": [],
             "widgets": {"systemSmall": {"type": "text", "text": "Hi"}, "background": \(background)}}
            """.utf8))
        }
        let gradient = try manifest(##"{"wallpaper": true, "dim": 0.25, "fallback": {"colors": ["#1E1E2E", "black"]}}"##)
        #expect(gradient.widgets.background == .gradient(.init(colors: [.hex(0x1E1E2E), .named(.black)])))
        #expect(MiniAppValidator.issues(in: gradient).isEmpty)
        #expect(try MiniAppManifest.decode(gradient.encoded()) == gradient)
        #expect(!String(decoding: try gradient.encoded(), as: UTF8.self).contains("wallpaper"))

        for background in [#"{"wallpaper": true}"#, #"{"wallpaper": true, "dim": null, "fallback": null}"#, ##"{"wallpaper": true, "fallback": "#12"}"##] {
            let plain = try manifest(background)
            #expect(plain.widgets.background == nil)
            #expect(MiniAppValidator.issues(in: plain).isEmpty)
        }
        #expect(MiniAppValidator.issues(in: try manifest(#"{"image": "wall.png"}"#)).map(\.path) == ["widgets.background"])
    }
}
