import Foundation
import Testing

struct FormatRevision24Tests {
    static func issues(widget: String, bindings: [String] = ["health.steps.today"]) throws -> [String] {
        let json = """
        {"formatVersion": 2, "id": "w", "name": "W", "symbol": "calendar", "tint": "blue", "version": 1,
         "dataBindings": \(String(decoding: try JSONEncoder().encode(bindings), as: UTF8.self)),
         "widgets": {"systemSmall": \(widget)}}
        """
        return MiniAppValidator.issues(in: try MiniAppManifest.decode(Data(json.utf8))).map(\.description)
    }

    static func node(_ json: String) throws -> MiniAppNode {
        try JSONDecoder().decode(MiniAppNode.self, from: Data(json.utf8))
    }

    static func context(_ now: String = "2026-12-16T16:05:00+01:00") -> DataContext {
        DataContext(snapshot: DataSnapshot(), date: Fixtures.date(now), locale: Fixtures.german, timeZone: Fixtures.berlin)
    }

    static func advent() throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/advent-countdown.miniapp.json")))
    }

    @Test func theAdventExampleValidatesRoundTripsAndComputesItsDoors() throws {
        let manifest = try Self.advent()
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        #expect(try MiniAppManifest.decode(manifest.encoded()) == manifest)
        guard case .hstack(let medium)? = manifest.widgets.systemMedium?.content,
              case .repeat(let grid) = medium.children[1].content else {
            Issue.record("unexpected layout")
            return
        }
        func look(_ index: Int, _ context: DataContext) -> String {
            let door = grid.item.resolvingColors(in: context.with(index: index))
            guard case .zstack(let stack) = door.content else { return "-" }
            let shape = stack.children[0].resolvingColors(in: context.with(index: index))
            let label = stack.children[1].resolvingColors(in: context.with(index: index))
            guard case .shape(let drawn) = shape.content, case .color(let fill)? = drawn.fill else { return "-" }
            return [fill.string, drawn.stroke?.string ?? "-", label.color?.string ?? "-"].joined(separator: " ")
        }
        let context = Self.context()
        #expect(grid.count(in: context) == 24 && grid.columns == 6)
        let open = "#CBA6F7 #CBA6F7 #1E1E2E", today = "#313244 #CDD6F4 #CDD6F4"
        #expect([0, 14, 15, 16, 23].map { look($0, context) } == [open, open, today, "#313244 #313244 #A6ADC8", "#F38BA8 #F38BA8 #1E1E2E"])
        #expect(look(23, Self.context("2026-12-24T09:00:00+01:00")) == today)
        #expect((0..<24).allSatisfy { look($0, Self.context("2026-12-27T09:00:00+01:00")) == open })
        #expect(look(0, Self.context("2026-11-30T12:00:00+01:00")) == "#313244 #313244 #A6ADC8")
        let inline = manifest.widgets.accessoryInline!.visibleNodes(in: context).compactMap { node, context -> String? in
            if case .text(let text) = node.content { TextTemplate.render(text.text, in: context) } else { nil }
        }
        #expect(inline == ["Noch 8 Tage"])
    }

    @Test func operandsTakeExpressionsAndKeepNumbersAndKeys() throws {
        let number = try Self.node(#"{"type": "number", "value": "=daysUntil(nextDate(12, 24))", "when": "day() < 24"}"#)
        guard case .number(let value) = number.content, case .expression(let expression) = value.value else {
            Issue.record("not an expression operand")
            return
        }
        #expect(expression.source == "=daysUntil(nextDate(12, 24))" && Self.context().format(value.value, as: .number) == "8")
        #expect(Self.context().shows(number.when) && !Self.context("2026-12-24T08:00:00+01:00").shows(number.when))
        let encoded = String(decoding: try JSONEncoder().encode(number), as: UTF8.self)
        #expect(encoded.contains(#""value":"=daysUntil(nextDate(12, 24))""#) && encoded.contains(#""when":"day() < 24""#))
        let broken = try Self.node(#"{"type": "ring", "value": "=1 +", "goal": 10}"#)
        if case .ring(let meter) = broken.content {
            #expect(Self.context().fraction(value: meter.value, goal: meter.goal) == 0)
        }
    }

    @Test func whenHidesComponentsAndRepeatDrawsItsItems() throws {
        let node = try Self.node(#"""
        {"type": "vstack", "children": [
          {"type": "text", "text": "hidden", "when": "=false"},
          {"type": "repeat", "count": "=weekday()", "item": {"type": "text", "text": "{=weekdayName(index + 1, 'short')}", "when": "=index != 1"}}
        ]}
        """#)
        let texts = node.visibleNodes(in: Self.context()).compactMap { node, context -> String? in
            if case .text(let text) = node.content { TextTemplate.render(text.text, in: context) } else { nil }
        }
        #expect(texts == ["Mo", "Mi"])
    }

    @Test func validatorReportsExpressionProblems() throws {
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "when": "=index > 2"}"#) == [
            "widgets.systemSmall.when: index is only defined inside a repeat item",
        ])
        #expect(try Self.issues(widget: #"{"type": "number", "value": "=weather.temperature + 1"}"#) == [
            "widgets.systemSmall.value: \"weather.temperature\" is missing from dataBindings",
        ])
        #expect(try Self.issues(widget: #"{"type": "progress", "value": "=weekdayName(1)", "goal": 7}"#) == [
            "widgets.systemSmall.value: must compute a number, not text",
        ])
        #expect(try Self.issues(widget: #"{"type": "text", "text": "{=day(health.steps.today)} {=format(now, 'fancy')}"}"#) == [
            "widgets.systemSmall.text: day() argument 1 must be a date, not a number",
            "widgets.systemSmall.text: unknown format \"fancy\"; use one of plain, number, decimal, percent, time, date, weekday, duration, unit",
        ])
        #expect(try Self.issues(widget: #"{"type": "switch", "value": "=1 = 2", "cases": {"a": {"type": "divider"}}}"#) == [
            "widgets.systemSmall.value: invalid expression: use == to compare",
        ])
        #expect(try Self.issues(widget: #"{"type": "text", "text": "{=1 +}"}"#) == [
            "widgets.systemSmall.text: invalid template: invalid expression: unexpected \"}\"",
        ])
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": 2.5, "columns": 0, "item": {"type": "text", "text": "{=index}"}}"#) == [
            "widgets.systemSmall.count: must be a whole number from 1 to 60, or an expression",
            "widgets.systemSmall.columns: must be 1 to 60",
        ])
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": 3, "item": {"type": "text", "text": "x", "when": "=index > health.steps.today"}}"#).isEmpty)
    }

    @Test func aRepeatCountsItsItemOncePerItem() throws {
        let item = #"{"type": "zstack", "children": [{"type": "divider"}, {"type": "divider"}, {"type": "divider"}, {"type": "divider"}, {"type": "divider"}, {"type": "divider"}]}"#
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": 57, "item": \#(item)}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": 58, "item": \#(item)}"#) == ["widgets.systemSmall: has more than 400 components"])
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": "=day()", "item": \#(item)}"#) == ["widgets.systemSmall: has more than 400 components"])
    }

    @Test func widgetsThatReadTheClockGetTimelineEntries() throws {
        #expect(WidgetClock.clock(of: try Self.advent().widgets) == .day)
        let hourly = try Self.node(#"{"type": "text", "text": "{=hour()}"}"#)
        #expect(WidgetClock.clock(of: MiniAppWidgets(systemSmall: hourly)) == .hour)
        let clocks = try ["{=now:time}", "{=format(now, 'time')}", "{date.now:time}", "{=now}", "{=addDays(now, 1):time}",
                          "{=now:date}", "{=text(now)}", "{date.now:weekday}", "{=today():date}"].map { text in
            WidgetClock.clock(of: MiniAppWidgets(systemSmall: try Self.node(#"{"type": "text", "text": "\#(text)"}"#)))
        }
        #expect(clocks == [.minute, .minute, .minute, .minute, .minute, .day, .day, .day, .day])
        #expect(WidgetClock.clock(of: try Fixtures.stepsManifest().widgets) == .none)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        let now = Fixtures.date("2026-12-16T21:20:30+01:00")
        let midnight = Fixtures.date("2026-12-17T00:00:00+01:00")
        #expect(WidgetClock.dates(for: .day, after: now, before: midnight, calendar: calendar).isEmpty)
        #expect(WidgetClock.dates(for: .hour, after: now, before: midnight, calendar: calendar) == [
            Fixtures.date("2026-12-16T22:00:00+01:00"), Fixtures.date("2026-12-16T23:00:00+01:00"),
        ])
        let minutes = WidgetClock.dates(for: .minute, after: now, before: midnight, calendar: calendar)
        #expect(minutes.count == 40 && minutes.first == Fixtures.date("2026-12-16T21:21:00+01:00")
            && minutes.last == Fixtures.date("2026-12-16T22:00:00+01:00"))
        let first = DataSnapshot(points: [DataKey.stepsToday: DataPoint(.number(1), updatedAt: now)])
        let second = DataSnapshot(points: [DataKey.stepsToday: DataPoint(.number(2), updatedAt: now)])
        let later = now.addingTimeInterval(1800)
        let entries = WidgetClock.entries([(now, first), (later, second)], adding: [now.addingTimeInterval(600), later, midnight])
        #expect(entries.map(\.0) == [now, now.addingTimeInterval(600), later, midnight])
        #expect(entries.map(\.1) == [first, first, second, second])
    }

    @Test func aVeryLongTemplateExpressionStopsAtTheLengthLimit() throws {
        let text = "{=" + String(repeating: "1+", count: 100_000) + "1}"
        #expect(throws: TextTemplate.ParseError.invalidExpression("longer than 500 characters")) { try TextTemplate(text) }
        #expect(try Self.issues(widget: #"{"type": "text", "text": "\#(text)"}"#)
            == ["widgets.systemSmall.text: invalid template: invalid expression: longer than 500 characters"])
        #expect(MiniAppExpression(parsing: "=" + String(repeating: "1+", count: 100_000) + "1").error?.message == "longer than 500 characters")
    }

    @Test func aGridCountsItsHiddenCellsAndRows() throws {
        func grid(_ item: String) -> String { #"{"type": "repeat", "count": 1, "columns": 8, "item": \#(item)}"# }
        let text = #"{"type": "text", "text": "x"}"#
        #expect(try Self.issues(widget: grid(grid(grid(text)))) == ["widgets.systemSmall: has more than 400 components"])
        #expect(try Self.issues(widget: grid(grid(text))).isEmpty)
    }

    @Test func aRepeatCountIsAWholeNumberOrAnExpression() throws {
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": "health.steps.today", "item": {"type": "divider"}}"#)
            == ["widgets.systemSmall.count: must be a whole number from 1 to 60, or an expression"])
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": "=health.steps.today", "item": {"type": "divider"}}"#).isEmpty)
    }

    @Test func canonicallyEquivalentSourcesStayDistinct() throws {
        let composed = MiniAppExpression(parsing: "='\u{E9}'"), decomposed = MiniAppExpression(parsing: "='e\u{301}'")
        #expect(composed != decomposed)
        guard case .text(let first)? = composed.evaluate(in: Self.context()),
              case .text(let second)? = decomposed.evaluate(in: Self.context()) else { Issue.record("no text"); return }
        #expect(Array(first.utf16) == [0xE9] && Array(second.utf16) == [0x65, 0x301])
        #expect(TextTemplate.render("{='e\u{301}'}", in: Self.context()).utf16.count == 2)
        #expect(TextTemplate.render("{='\u{E9}'}", in: Self.context()).utf16.count == 1)
    }

    @Test func theNextDayStartsWhereTheCalendarSays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        #expect(WidgetClock.nextDay(after: Fixtures.date("2026-09-05T12:00:00-04:00"), calendar: calendar)
            == Fixtures.date("2026-09-06T01:00:00-03:00"))
        #expect(WidgetClock.nextDay(after: Fixtures.date("2026-04-04T23:30:00-04:00"), calendar: calendar)
            == Fixtures.date("2026-04-05T00:00:00-04:00"))
        calendar.timeZone = Fixtures.berlin
        #expect(WidgetClock.nextDay(after: Fixtures.date("2026-12-16T21:20:30+01:00"), calendar: calendar)
            == Fixtures.date("2026-12-17T00:00:00+01:00"))
    }

    @Test func aComputedColorTakesItsValueWhenThatIsAColor() throws {
        let context = Self.context()
        #expect(try Self.node(#"{"type": "text", "text": "x", "color": "=weekday() == 3 ? '#cba6f7' : 'red'"}"#)
            .resolvingColors(in: context).color == .hex(0xCBA6F7))
        #expect(try Self.node(#"{"type": "text", "text": "x", "color": "=weekday() == 3 ? 'mauve' : 'red'"}"#)
            .resolvingColors(in: context).color == nil)
        guard case .vstack(let stack) = try Self.node(#"{"type": "vstack", "background": "=1", "children": []}"#).resolvingColors(in: context).content else {
            Issue.record("not a stack")
            return
        }
        #expect(stack.background == nil)
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "color": "=weekday() == 7 ? 'mauve' : 1"}"#)
            == ["widgets.systemSmall.color: must compute a color name or #RRGGBB, not number",
                #"widgets.systemSmall.color: "mauve" is not a color; use a name such as red or #RRGGBB"#])
        #expect(try Self.issues(widget: ##"{"type": "text", "text": "x", "color": "=day() > 1 ? '#+12345' : 'red'"}"##)
            == [##"widgets.systemSmall.color: "#+12345" is not a color; use a name such as red or #RRGGBB"##])
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": 2, "item": {"type": "text", "text": "x", "when": "=has('index')"}}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "when": "=has('index')"}"#)
            == ["widgets.systemSmall.when: index is only defined inside a repeat item"])
        #expect(try Self.issues(widget: #"{"type": "shape", "shape": "circle", "fill": "=day() > 3", "stroke": "=state.x"}"#) == [
            "widgets.systemSmall.fill: must compute a color name or #RRGGBB, not true or false",
            #"widgets.systemSmall.stroke: "state.x" is not declared in state"#,
        ])
        #expect(try Self.issues(widget: #"{"type": "symbol", "name": "star", "colors": ["=red"]}"#)
            == ["widgets.systemSmall.colors: " + MiniAppColor.computedOnly])
    }

    @Test func theKalenderblattExampleShowsThisWeekFromMonday() throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/kalenderblatt.miniapp.json")))
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        guard case .vstack(let small)? = manifest.widgets.systemSmall?.content,
              case .repeat(let strip) = small.children[5].content,
              case .vstack(let cell) = strip.item.content,
              case .text(let date) = cell.children[1].content else {
            Issue.record("unexpected layout")
            return
        }
        let context = Self.context("2027-01-01T10:00:00+01:00")
        #expect((0..<7).map { TextTemplate.render(date.text, in: context.with(index: $0)) } == ["28", "29", "30", "31", "1", "2", "3"])
        let looks = (0..<7).map { index -> String in
            let item = strip.item.resolvingColors(in: context.with(index: index))
            guard case .vstack(let resolved) = item.content, case .color(let background)? = resolved.background else { return "-" }
            return background.string + " " + (item.color?.string ?? "-")
        }
        #expect([looks[3], looks[4], looks[6]] == ["#1E1E2E #CDD6F4", "#CBA6F7 #1E1E2E", "#1E1E2E #F38BA8"])
    }

    @Test func aSwitchDrawsMissingWhenItsValueHasNoData() throws {
        let missing = try Self.node(#"""
            {"type": "switch", "value": "health.steps.today", "cases": {"0": {"type": "divider"}},
             "default": {"type": "spacer"}, "missing": {"type": "text", "text": "no data"}}
            """#)
        let plain = try Self.node(#"{"type": "switch", "value": "health.steps.today", "cases": {"0": {"type": "divider"}}, "default": {"type": "spacer"}}"#)
        guard case .switch(let withMissing) = missing.content, case .switch(let without) = plain.content else {
            Issue.record("not a switch")
            return
        }
        let none = Self.context()
        var zero = Self.context()
        zero.snapshot = DataSnapshot(points: [DataKey.stepsToday: DataPoint(.number(0), updatedAt: Fixtures.date("2026-12-16T16:00:00+01:00"))])
        #expect(withMissing.selected(in: none)?.content.type == "text")
        #expect(withMissing.selected(in: zero)?.content.type == "divider")
        #expect(without.selected(in: none)?.content.type == "spacer")
        #expect(TextTemplate.render("{=has('health.steps.today') ? 'ja' : 'nein'}", in: none) == "nein")
        #expect(TextTemplate.render("{=has('health.steps.today') ? 'ja' : 'nein'}", in: zero) == "ja")
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "when": "=has('weather.temperature')"}"#)
            == [#"widgets.systemSmall.when: "weather.temperature" is missing from dataBindings"#])
    }

    @Test func hugeRepeatNumbersAreRejectedWithoutOverflow() throws {
        let item = #"{"type": "text", "text": "x"}"#
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": 3, "columns": 9223372036854775807, "item": \#(item)}"#)
            == ["widgets.systemSmall.columns: must be 1 to 60"])
        #expect(try Self.issues(widget: #"{"type": "repeat", "count": 9223372036854775807, "columns": 6, "item": \#(item)}"#)
            == ["widgets.systemSmall.count: must be a whole number from 1 to 60, or an expression"])
        guard case .repeat(let grid) = try Self.node(#"{"type": "repeat", "count": "=day()", "columns": 9223372036854775807, "item": \#(item)}"#).content else {
            Issue.record("not a repeat")
            return
        }
        #expect(grid.gridColumns == 60 && grid.maximumLayout.cells == 60)
    }

    @Test func aDeepChainOfMissingComponentsDecodesOnce() throws {
        var json = #"{"type": "divider"}"#
        for _ in 0..<20 { json = #"{"type": "switch", "value": "health.steps.today", "cases": {"0": {"type": "divider"}}, "missing": \#(json)}"# }
        let started = ContinuousClock.now
        let node = try Self.node(json)
        // Decoding each missing twice took 2^depth steps: seconds at depth 16, minutes at 20. Once is far below this.
        #expect(ContinuousClock.now - started < .seconds(2))
        #expect(node.unreadable.isEmpty)
    }

    @Test func everyBranchOfAConditionMustFitItsField() throws {
        #expect(try Self.issues(widget: #"{"type": "text", "text": "x", "color": "=day() > 0 ? 1 : false"}"#) == [
            "widgets.systemSmall.color: must compute a color name or #RRGGBB, not number",
            "widgets.systemSmall.color: must compute a color name or #RRGGBB, not true or false",
        ])
        #expect(try Self.issues(widget: #"{"type": "number", "value": "=day() > 0 ? 'bad' : false"}"#) == [
            "widgets.systemSmall.value: must compute a number, not text",
            "widgets.systemSmall.value: must compute a number, not true or false",
        ])
        #expect(try Self.issues(widget: #"{"type": "number", "value": "=has('health.steps.today') ? health.steps.today : 0"}"#).isEmpty)
        #expect(try Self.issues(widget: #"{"type": "number", "value": "=(day() > 0 ? 'bad' : false) + 0"}"#)
            == ["widgets.systemSmall.value: must compute a number, not text"])
        #expect(try Self.issues(widget: #"{"type": "number", "value": "=(day() > 0 ? 1 : 'x') * 2"}"#)
            == ["widgets.systemSmall.value: * needs numbers, not text and a number"])
        #expect(try Self.issues(widget: #"{"type": "number", "value": "=-(day() > 0 ? 'bad' : 1)"}"#)
            == ["widgets.systemSmall.value: - needs a number, not text"])
        #expect(try Self.issues(widget: #"{"type": "number", "value": "=abs(day() > 0 ? 'bad' : 1)"}"#)
            == ["widgets.systemSmall.value: abs() argument 1 must be a number, not text"])
        for text in ["{='a' + (day() > 0 ? 1 : 'x')}", "{=(day() > 15 ? 'Since ' : 15) + (day() > 15 ? today() : ' days')}",
                     "{=-(day() > 0 ? 'bad' : 1)}", "{=abs(day() > 0 ? 'bad' : 1)}"] {
            #expect(try Self.issues(widget: #"{"type": "text", "text": "\#(text)"}"#).isEmpty, "\(text)")
        }
    }

    @Test func formatReadsANestedFallbackOnce() throws {
        var source = "health.steps.today"
        for _ in 0..<15 { source = "format(\(source) ?? 0, 'unit')" }
        let expression = try MiniAppExpression("=" + source)
        var context = Self.context()
        context.snapshot.merge([DataKey.stepsToday: DataPoint(.number(20), updatedAt: context.date)])
        let started = ContinuousClock.now
        for _ in 0..<100 { #expect(expression.evaluate(in: context) == .text("20")) }
        #expect(ContinuousClock.now - started < .seconds(1))
    }

    @Test func aHiddenInputGivesNoValue() throws {
        let layout = try Self.node(#"""
        {"type": "vstack", "children": [{"type": "field", "name": "msg", "when": "=state.open == 1"},
         {"type": "toggle", "title": "Open", "name": "open"}]}
        """#)
        var context = Self.context()
        #expect(layout.drawnInputNames(in: context) == ["open"])
        context.snapshot.merge(["state.open": DataPoint(.number(1), updatedAt: context.date)])
        #expect(layout.drawnInputNames(in: context) == ["msg", "open"])
    }
}
