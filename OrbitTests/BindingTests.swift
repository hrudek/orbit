import Foundation
import Testing

struct BindingTests {
    let now = Fixtures.date("2026-12-12T14:05:00Z")
    let midnight = Fixtures.date("2026-12-12T23:00:00Z")

    var context: DataContext {
        DataContext(
            snapshot: DataSnapshot(points: [
                DataKey.stepsToday: DataPoint(.number(6843), updatedAt: now, expiresAt: midnight),
                DataKey.stepsGoal: DataPoint(.number(10_000), updatedAt: now),
                DataKey.stepsProgress: DataPoint(.number(0.6843), updatedAt: now, expiresAt: midnight),
                DataKey.stepsUpdated: DataPoint(.date(now), updatedAt: now),
            ]),
            date: now, locale: Fixtures.german, timeZone: Fixtures.berlin
        )
    }

    @Test func templateFormatsBoundValues() {
        #expect(TextTemplate.render("{health.steps.today:number} / {health.steps.goal:number}", in: context) == "6.843 / 10.000")
        #expect(TextTemplate.render("{health.steps.progress:percent} vom Tagesziel", in: context) == "68\u{00A0}% vom Tagesziel")
        #expect(TextTemplate.render("Stand {health.steps.updated:time}", in: context) == "Stand 15:05")
        #expect(TextTemplate.render("{date.now:weekday}, {date.now:date}", in: context) == "Samstag, 12.12.2026")
        #expect(TextTemplate.render("{health.steps.today}", in: context) == "6843")
        #expect(TextTemplate.render("{health.steps.progress:decimal}", in: context) == "0,7")
    }

    @Test func staticTextAndEscapes() throws {
        #expect(TextTemplate.render("Schritte", in: context) == "Schritte")
        #expect(TextTemplate.render("{{wörtlich}} {health.steps.goal:number}", in: context) == "{wörtlich} 10.000")
        #expect(throws: TextTemplate.ParseError.unmatchedClosingBrace) { try TextTemplate("a } b") }
        #expect(throws: TextTemplate.ParseError.emptyKey) { try TextTemplate("{ :number}") }
        #expect(try TextTemplate("a{x:time}b").parts == [.literal("a"), .value(key: "x", format: .time), .literal("b")])
    }

    @Test func missingAndExpiredValuesReadAsMissing() {
        var tomorrow = context
        tomorrow.date = midnight
        #expect(tomorrow.value(for: DataKey.stepsToday) == nil)
        #expect(tomorrow.value(for: DataKey.stepsGoal) == .number(10_000))
        #expect(TextTemplate.render("{health.steps.today:number} Schritte", in: tomorrow) == "– Schritte")
        #expect(TextTemplate.render("{weather.now}", in: context) == "–")
        #expect(context.format(.binding("weather.now"), as: .number) == "–")
    }

    @Test func dateNowIsTheContextDate() {
        #expect(context.value(for: DataKey.dateNow) == .date(now))
    }

    @Test func operandsAndFractions() {
        let steps = MiniAppOperand.binding(DataKey.stepsToday)
        let goal = MiniAppOperand.binding(DataKey.stepsGoal)
        #expect(context.number(steps) == 6843)
        #expect(context.number(.constant(2)) == 2)
        #expect(context.number(.binding(DataKey.stepsUpdated)) == nil)
        #expect(context.fraction(value: steps, goal: goal) == 0.6843)
        #expect(context.fraction(value: .constant(12), goal: .constant(10)) == 1)
        #expect(context.fraction(value: steps, goal: .constant(0)) == 0)
        #expect(context.fraction(value: .binding("missing"), goal: goal) == 0)
        #expect(context.format(steps, as: .number) == "6.843")
    }

    @Test func stepsFromAnEarlierDayReadAsZero() {
        var tomorrow = DataContext(snapshot: DataSnapshot(points: DataSnapshot.steps(6_843, at: now)),
                                   date: now, locale: Fixtures.german, timeZone: Fixtures.berlin)
        tomorrow.date = now.addingTimeInterval(86_400)
        #expect(TextTemplate.render("{health.steps.today:number} Schritte", in: tomorrow) == "0 Schritte")
        #expect(tomorrow.fraction(value: .binding(DataKey.stepsToday), goal: .binding(DataKey.stepsGoal)) == 0)
        #expect(TextTemplate.render("{health.steps.progress:percent}", in: tomorrow) == "0\u{00A0}%")
    }

    @Test func stepPointsExpireAtTheNextMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        let points = DataSnapshot.steps(2_500, goal: 5_000, at: now, calendar: calendar)
        #expect(points[DataKey.stepsToday]?.expiresAt == midnight)
        #expect(points[DataKey.stepsProgress]?.value == .number(0.5))
        #expect(points[DataKey.stepsGoal]?.expiresAt == nil)
        #expect(points[DataKey.stepsUpdated]?.value == .date(now))
    }

    @Test func snapshotMergeKeepsOtherKeys() {
        var snapshot = context.snapshot
        snapshot.merge([DataKey.stepsToday: DataPoint(.number(7000), updatedAt: midnight)])
        #expect(snapshot.points[DataKey.stepsToday]?.value == .number(7000))
        #expect(snapshot.points[DataKey.stepsGoal]?.value == .number(10_000))
    }
}
