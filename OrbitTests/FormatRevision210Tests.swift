import Foundation
import Testing

struct FormatRevision210Tests {
    struct LayoutCase: Decodable {
        var note: String
        var values: [Double?]
        var width: Double
        var spacing: Double?
        var minLength: Double?
        var pieces: [[Double]]
    }

    static func layoutCases() throws -> [LayoutCase] {
        struct Index: Decodable { var cases: [LayoutCase] }
        return try JSONDecoder().decode(Index.self, from: Data(contentsOf: Fixtures.docURL("fixtures/segmented-bar-layout.json"))).cases
    }

    static func issues(_ widget: String) throws -> [String] {
        try FormatRevision24Tests.issues(widget: widget)
    }

    static func bar(_ json: String) throws -> MiniAppNode.SegmentedBar {
        guard case .segmentedBar(let bar) = try FormatRevision24Tests.node(json).content else { throw CocoaError(.coderInvalidValue) }
        return bar
    }

    @Test(arguments: try layoutCases())
    func segmentsLieWhereTheSharedCasesSay(_ layout: LayoutCase) {
        let pieces = MiniAppNode.SegmentedBar.pieces(
            shares: MiniAppNode.SegmentedBar.shares(layout.values), width: layout.width,
            spacing: layout.spacing ?? MiniAppNode.SegmentedBar.defaultSpacing, minLength: layout.minLength ?? 0)
        #expect(pieces.map(\.index) == layout.pieces.map { Int($0[0]) }, "\(layout.note)")
        for (piece, expected) in zip(pieces, layout.pieces) {
            #expect(abs(piece.start - expected[1]) < 1e-9 && abs(piece.length - expected[2]) < 1e-9, "\(layout.note): \(piece)")
        }
    }

    @Test func aBarReadsDataExpressionsAndConstants() throws {
        let bar = try Self.bar(#"""
        {"type": "segmentedBar", "segments": [
          {"value": 30, "color": "red"}, {"value": "health.steps.today", "color": "blue"},
          {"value": "=5 * 2", "color": "green"}, {"value": "=1 / 0", "color": "pink"}]}
        """#)
        #expect(bar.shares(in: FormatRevision24Tests.context()) == [0.75, 0, 0.25, 0])
    }

    @Test func voiceOverReadsTheDrawnSegmentsWithTheirShares() throws {
        let context = FormatRevision24Tests.context()
        let bar = try Self.bar(#"""
        {"type": "segmentedBar", "segments": [
          {"value": 3, "color": "red", "label": "KW {=pad(7, 2)}"}, {"value": 0, "color": "blue", "label": "Leer"}, {"value": 1, "color": "green"}]}
        """#)
        #expect(bar.accessibilityText(in: context).replacingOccurrences(of: "\u{a0}", with: " ") == "KW 07 75 %, 25 %")
        let empty = try Self.bar(#"{"type": "segmentedBar", "segments": [{"value": 0, "color": "red", "label": "Leer"}]}"#)
        #expect(empty.accessibilityText(in: context).isEmpty)
    }

    @Test func opacityTellsSegmentsApartWithoutColors() {
        for (index, opacity) in [1, 0.65, 0.3].enumerated() {
            #expect(abs(MiniAppNode.SegmentedBar.monochromeOpacity(of: index, count: 3) - opacity) < 1e-9)
        }
        #expect(MiniAppNode.SegmentedBar.monochromeOpacity(of: 0, count: 1) == 1)
    }

    @Test func computedSegmentAndTrackColorsResolve() throws {
        let context = FormatRevision24Tests.context()
        let node = try FormatRevision24Tests.node(#"""
        {"type": "segmentedBar", "track": "=true ? 'gray' : 'red'", "segments": [
          {"value": 1, "color": "=1 > 2 ? 'red' : '#00FF00'"}, {"value": 1, "color": "=text(now())"}, {"value": 1, "color": "blue"}]}
        """#).resolvingColors(in: context)
        guard case .segmentedBar(let bar) = node.content else {
            Issue.record("not a bar")
            return
        }
        #expect(bar.segments.map(\.color.string) == ["#00FF00", "tint", "blue"] && bar.track == .named(.gray))
    }

    @Test func aBarFollowsTheClockOfItsValuesAndLabels() throws {
        func clock(_ segment: String) throws -> MiniAppExpression.Clock {
            try FormatRevision24Tests.node(#"{"type": "segmentedBar", "segments": [\#(segment)]}"#).clock
        }
        let still = try clock(#"{"value": 1, "color": "red"}"#)
        #expect(try clock(#"{"value": "=minute()", "color": "red"}"#) > still)
        #expect(try clock(#"{"value": 1, "color": "red", "label": "{=minute()}"}"#) > still)
        #expect(try clock(#"{"value": 1, "color": "=minute() > 30 ? 'red' : 'blue'"}"#) > still)
    }

    @Test func fixturesRoundTrip() throws {
        for file in ["manifests/v2-format-2-10.json", "segmented-bar/api-spend.miniapp.json", "segmented-bar/edges.miniapp.json"] {
            let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/\(file)")))
            #expect(MiniAppValidator.issues(in: manifest).isEmpty, "\(file)")
            #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest, "\(file)")
        }
    }

    @Test func barProblemsNameTheirField() throws {
        func bar(_ segments: String, _ options: String = "") -> String { #"{"type": "segmentedBar", "segments": [\#(segments)]\#(options)}"# }
        let one = #"{"value": 1, "color": "red"}"#
        let path = "widgets.systemSmall"
        #expect(try Self.issues(bar(one)).isEmpty)
        #expect(try Self.issues(bar("")) == ["\(path).segments: needs 1 to 20 segments"])
        #expect(try Self.issues(bar(Array(repeating: one, count: 21).joined(separator: ","))) == ["\(path).segments: needs 1 to 20 segments"])
        #expect(try Self.issues(bar(#"{"value": 1}"#)) == ["\(path): invalid component \"segmentedBar\": missing color"])
        #expect(try Self.issues(bar(#"{"value": 1, "color": "reddish"}"#)) == ["\(path): invalid component \"segmentedBar\": unreadable color"])
        #expect(try Self.issues(bar(#"{"value": "weather.temperature", "color": "red"}"#))
            == ["\(path).segments[0].value: \"weather.temperature\" is missing from dataBindings"])
        #expect(try Self.issues(bar(#"{"value": "='a'", "color": "=1"}"#)).map { $0.prefix { $0 != ":" } }
            == ["\(path).segments[0].color", "\(path).segments[0].value"])
        #expect(try Self.issues(bar(#"{"value": 1, "color": "red", "label": null}"#)) == ["\(path).segments[0].label: \(MiniAppValidator.unreadableMessage)"])
        for blank in ["", " ", #"\n"#, #"\u0085"#] {
            #expect(try Self.issues(bar(#"{"value": 1, "color": "red", "label": "\#(blank)"}"#)) == ["\(path).segments[0].label: must not be empty"])
        }
        #expect(try Self.issues(bar(one, #", "height": 0, "spacing": -1, "cornerRadius": -1, "minLength": -1, "track": "greyish""#)) == [
            "\(path).track: \(MiniAppValidator.unreadableMessage)", "\(path).height: must be 1 to 200 points",
            "\(path).spacing: must be 0 or more", "\(path).cornerRadius: must be 0 or more", "\(path).minLength: must be 0 or more"])
    }

    @Test func trackingAndTheTextBaselineAreChecked() throws {
        #expect(try Self.issues(#"{"type": "hstack", "alignment": "firstTextBaseline", "children": [{"type": "text", "text": "9", "tracking": -1.8}]}"#).isEmpty)
        #expect(try Self.issues(#"{"type": "text", "text": "9", "tracking": -21}"#) == ["widgets.systemSmall.tracking: must be -20 to 20 points"])
        #expect(try Self.issues(#"{"type": "number", "value": 9, "tracking": "wide"}"#) == ["widgets.systemSmall.tracking: \(MiniAppValidator.unreadableMessage)"])
        let baseline = #""alignment": "firstTextBaseline""#, item = #"{"type": "text", "text": "9"}"#
        for (widget, field) in [
            (#"{"type": "vstack", \#(baseline), "children": []}"#, "alignment"), (#"{"type": "zstack", \#(baseline), "children": []}"#, "alignment"),
            (#"{"type": "repeat", "count": 2, \#(baseline), "item": \#(item)}"#, "alignment"), (#"{"type": "text", "text": "9", \#(baseline)}"#, "alignment"),
            (#"{"type": "spacer", "frame": {\#(baseline)}}"#, "frame.alignment"),
        ] {
            #expect(try Self.issues(widget) == ["widgets.systemSmall.\(field): firstTextBaseline only works in an hstack"])
        }
    }
}
