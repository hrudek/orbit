import Foundation
import Testing

struct HealthQueryTests {
    let calendar: Calendar = {
        var calendar = QueryFixtures.calendar
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Friday, 10:00 in Berlin.
    let now = Fixtures.date("2026-12-18T09:00:00Z")
    let today = Fixtures.date("2026-12-17T23:00:00Z")

    func health(_ params: [String: QueryValue]) throws -> HealthQuery {
        try HealthQuery(params: params.merging(["type": .text("stepCount")]) { first, _ in first })
    }

    func problems(_ make: () throws -> Any) -> [String] {
        do {
            _ = try make()
            return []
        } catch {
            return (error as? QueryProblems)?.problems.map(\.param) ?? ["?"]
        }
    }

    func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today)!
    }

    @Test func healthParametersDefaultByTypeKind() throws {
        let steps = try health([:])
        #expect(steps.aggregate == .sum)
        #expect(steps.days == 1)
        #expect(steps.limit == 1)
        let heart = try HealthQuery(params: ["type": .text("heartRate"), "bucket": .text("day")])
        #expect(heart.aggregate == .avg)
        #expect(heart.limit == 7)
        #expect(heart.statistic == .average)
        #expect(try HealthQuery(params: ["type": .text("mindfulSession")]).aggregate == .count)
        #expect(try health(["aggregate": .text("avg")]).statistic == .sum)
        #expect(try health(["bucket": .text("week"), "buckets": .number(4)]).limit == 4)
    }

    @Test func badHealthParametersNameTheirField() {
        #expect(problems { try HealthQuery(params: [:]) } == ["type"])
        #expect(problems { try HealthQuery(params: ["type": .text("steps")]) } == ["type"])
        #expect(problems { try health(["aggregate": .text("min")]) } == ["aggregate"])
        #expect(problems { try HealthQuery(params: ["type": .text("heartRate"), "aggregate": .text("sum")]) } == ["aggregate"])
        #expect(problems { try HealthQuery(params: ["type": .text("mindfulSession"), "aggregate": .text("avg")]) } == ["aggregate"])
        #expect(problems { try health(["days": .number(91)]) } == ["days"])
        #expect(problems { try health(["bucket": .text("month")]) } == ["bucket"])
        #expect(problems { try health(["bucket": .text("day"), "days": .number(7)]) } == ["days"])
        #expect(problems { try health(["buckets": .number(7)]) } == ["buckets"])
        #expect(problems { try health(["bucket": .text("day"), "buckets": .number(32)]) } == ["buckets"])
        #expect(problems { try health(["unit": .text("km")]) } == ["unit"])
        #expect(problems { try WorkoutsQuery(params: ["activity": .text("Jogging")]) } == ["activity"])
        #expect(problems { try SleepQuery(params: ["nights": .number(15)]) } == ["nights"])
    }

    @Test func bucketsEndWithTodayAndWeeksStartOnTheCalendarsFirstDay() throws {
        let window = try health(["days": .number(7)]).buckets(at: now, calendar: calendar)
        #expect(window == [DateInterval(start: day(-6), end: day(1))])
        let days = try health(["bucket": .text("day"), "buckets": .number(3)]).buckets(at: now, calendar: calendar)
        #expect(days.map(\.start) == [day(-2), day(-1), day(0)])
        #expect(days.last?.end == day(1))
        let weeks = try health(["bucket": .text("week"), "buckets": .number(2)]).buckets(at: now, calendar: calendar)
        #expect(weeks.map(\.start) == [day(-11), day(-4)])
        #expect(weeks.map(\.end) == [day(-4), day(1)])
    }

    @Test func rowsReadTheSeriesOfTheirWindow() throws {
        let query = try health(["bucket": .text("day"), "buckets": .number(3)])
        let inputs = QueryInputs(health: HealthQueryInputs(series: [query: HealthSeries(start: day(-2), values: [4_000, nil, 2_500], whole: 6_500)]))
        let result = try #require(query.rows(inputs, at: now, calendar: calendar))
        #expect(result.rows.map { $0["value"] } == [.number(4_000), .number(0), .number(2_500)])
        #expect(result.rows.map { $0["date"] } == [.date(day(-2)), .date(day(-1)), .date(day(0))])
        #expect(result.summary == ["value": .number(6_500)])
        #expect(result.changes == [day(1)])
        #expect(query.rows(inputs, at: day(1).addingTimeInterval(60), calendar: calendar) == nil)
        #expect(query.rows(QueryInputs(health: HealthQueryInputs()), at: now, calendar: calendar) == nil)
        #expect(query.rows(QueryInputs(), at: now, calendar: calendar) == nil)
    }

    @Test func cumulativeAveragesArePerDayAndDiscreteGapsStayEmpty() throws {
        let average = try health(["aggregate": .text("avg"), "bucket": .text("week"), "buckets": .number(2)])
        let series = HealthSeries(start: day(-11), values: [70_000, 25_000], whole: 95_000)
        let rows = try #require(average.rows(QueryInputs(health: HealthQueryInputs(series: [average: series])), at: now, calendar: calendar))
        #expect(rows.rows.map { $0["value"] } == [.number(10_000), .number(5_000)])
        #expect(rows.summary["value"] == .number(95_000 / 12))
        let heart = try HealthQuery(params: ["type": .text("heartRate"), "aggregate": .text("max"), "bucket": .text("day"), "buckets": .number(2)])
        let gaps = HealthSeries(start: day(-1), values: [nil, 120], whole: nil)
        let heartRows = try #require(heart.rows(QueryInputs(health: HealthQueryInputs(series: [heart: gaps])), at: now, calendar: calendar))
        #expect(heartRows.rows[0]["value"] == nil)
        #expect(heartRows.rows[1]["value"] == .number(120))
        #expect(heartRows.summary.isEmpty)
    }

    @Test func categorySeriesCountsEntriesOrTheirTime() throws {
        let entries = [
            CategoryEntry(start: day(-1).addingTimeInterval(3_600), end: day(-1).addingTimeInterval(4_200), value: 0),
            CategoryEntry(start: day(0).addingTimeInterval(-300), end: day(0).addingTimeInterval(300), value: 0),
        ]
        let count = try HealthQuery(params: ["type": .text("mindfulSession"), "bucket": .text("day"), "buckets": .number(2)])
        #expect(count.series(entries: entries, at: now, calendar: calendar) == HealthSeries(start: day(-1), values: [2, 0], whole: 2))
        let duration = try HealthQuery(params: ["type": .text("mindfulSession"), "aggregate": .text("duration"), "bucket": .text("day"),
                                                "buckets": .number(2)])
        #expect(duration.series(entries: entries, at: now, calendar: calendar) == HealthSeries(start: day(-1), values: [900, 300], whole: 1_200))
    }

    @Test func workoutsAreNewestFirstAndFilteredByActivity() throws {
        let run = WorkoutEntry(activity: "Running", start: day(0).addingTimeInterval(7 * 3_600), end: day(0).addingTimeInterval(8 * 3_600),
                               duration: 3_600, activeEnergy: 500, distance: 10_000)
        let yoga = WorkoutEntry(activity: "Yoga", start: day(-1).addingTimeInterval(18 * 3_600), end: day(-1).addingTimeInterval(19 * 3_600),
                                duration: 3_600, activeEnergy: 150, distance: nil)
        let old = WorkoutEntry(activity: "Running", start: day(-9), end: day(-9).addingTimeInterval(1_800), duration: 1_800, activeEnergy: 250,
                               distance: 5_000)
        let inputs = QueryInputs(health: HealthQueryInputs(workouts: HealthSamples(since: day(-30), items: [old, yoga, run])))
        let all = try #require(try WorkoutsQuery(params: [:]).rows(inputs, at: now, calendar: calendar))
        #expect(all.rows.map { $0["type"] } == [.text("Running"), .text("Yoga")])
        #expect(all.rows[0]["distance"] == .number(10_000))
        #expect(all.rows[1]["distance"] == nil)
        #expect(all.rows[0]["activeEnergy"] == .number(500))
        let runs = try #require(try WorkoutsQuery(params: ["activity": .text("running"), "days": .number(14), "limit": .number(1)])
            .rows(inputs, at: now, calendar: calendar))
        #expect(runs.rows.map { $0["start"] } == [.date(run.start)])
        #expect(runs.total == 2)
        let late = QueryInputs(health: HealthQueryInputs(workouts: HealthSamples(since: day(-3), items: [run])))
        #expect(try WorkoutsQuery(params: [:]).rows(late, at: now, calendar: calendar) == nil)
    }

    @Test func sleepRowsAreOneLongestSleepPerNightOldestFirst() throws {
        let night = [
            SleepSample(start: day(0).addingTimeInterval(-2 * 3_600), end: day(0).addingTimeInterval(3_600), stage: .core),
            SleepSample(start: day(0).addingTimeInterval(3_600), end: day(0).addingTimeInterval(2 * 3_600), stage: .deep),
            SleepSample(start: day(0).addingTimeInterval(2 * 3_600), end: day(0).addingTimeInterval(2.5 * 3_600), stage: .awake),
            SleepSample(start: day(0).addingTimeInterval(2.5 * 3_600), end: day(0).addingTimeInterval(6 * 3_600), stage: .rem),
            SleepSample(start: day(0).addingTimeInterval(13 * 3_600), end: day(0).addingTimeInterval(13.5 * 3_600), stage: .asleepUnspecified),
        ]
        let query = try SleepQuery(params: ["nights": .number(2)])
        let inputs = QueryInputs(health: HealthQueryInputs(sleep: HealthSamples(since: query.readStart(at: now, calendar: calendar), items: night)))
        let result = try #require(query.rows(inputs, at: now.addingTimeInterval(6 * 3_600), calendar: calendar))
        #expect(result.rows.count == 2)
        #expect(result.total == 1)
        #expect(result.rows[0] == ["date": .date(day(-1)), "asleep": .number(0), "inBed": .number(0), "deep": .number(0), "rem": .number(0),
                                   "core": .number(0), "awake": .number(0)])
        let last = result.rows[1]
        #expect(last["date"] == .date(day(0)))
        #expect(last["asleep"] == .number(7.5 * 3_600))
        #expect(last["inBed"] == .number(8 * 3_600))
        #expect(last["deep"] == .number(3_600))
        #expect(last["awake"] == .number(1_800))
        #expect(last["bedtime"] == .date(night[0].start))
        #expect(last["wakeTime"] == .date(night[3].end))
        #expect(query.rows(QueryInputs(health: HealthQueryInputs(sleep: HealthSamples(since: day(0), items: night))), at: now, calendar: calendar) == nil)
    }

    @Test func requestCoversEveryAppsHealthQueries() throws {
        let manifest = try QueryFixtures.manifest(queries: """
        {"steps": {"source": "health", "type": "stepCount", "bucket": "day"}, "runs": {"source": "workouts", "days": 30},
         "walks": {"source": "workouts"}, "sleep": {"source": "sleep", "nights": 3}, "shifts": {"source": "calendar"}}
        """)
        let request = HealthQueryRequest([manifest], at: now, calendar: calendar)
        #expect(request.health.map(\.type.id) == ["stepCount"])
        #expect(request.workoutsSince == day(-29))
        #expect(request.sleepSince == day(-3))
        #expect(manifest.queryPermissions == [.health, .calendar])
        #expect(HealthQueryRequest([], at: now, calendar: calendar).isEmpty)
    }

    @Test func healthValuesKeepTheirEarlierValuesWhileHealthKitCannotBeRead() throws {
        let manifest = try QueryFixtures.manifest(queries: #"{"steps": {"source": "health", "type": "stepCount"}, "shifts": {"source": "calendar"}}"#)
        let earlier = [
            "query@shift-plan.steps.1.value": DataPoint(.number(3_000), updatedAt: now),
            "query@shift-plan.shifts.count": DataPoint(.number(2), updatedAt: now),
            "query@other.steps.1.value": DataPoint(.number(1), updatedAt: now),
        ]
        let points = MiniAppQueries.points(for: manifest, inputs: QueryInputs(), at: now, calendar: calendar, earlier: earlier)
        #expect(points == ["query@shift-plan.steps.1.value": DataPoint(.number(3_000), updatedAt: now)])
        let query = try #require(manifest.parsedQueries["steps"] as? HealthQuery)
        let inputs = QueryInputs(health: HealthQueryInputs(series: [query: HealthSeries(start: today, values: [4_200], whole: 4_200)]))
        let fresh = MiniAppQueries.points(for: manifest, inputs: inputs, at: now, calendar: calendar, earlier: earlier)
        #expect(fresh["query@shift-plan.steps.value"]?.value == .number(4_200))
        #expect(fresh["query@shift-plan.steps.1.value"]?.expiresAt == day(1))
    }

    @Test func validatorReadsSummaryAndFieldsOfHealthQueries() throws {
        func issues(_ text: String) throws -> [String] {
            let manifest = try QueryFixtures.manifest(
                queries: #"{"steps": {"source": "health", "type": "stepCount", "bucket": "day"}, "shifts": {"source": "calendar"}}"#,
                widget: #"{"type": "text", "text": "\#(text)"}"#)
            return MiniAppValidator.issues(in: manifest).map(\.description)
        }
        #expect(try issues("{query.steps.value} {query.steps.7.value} {query.steps.1.date:weekday}").isEmpty)
        #expect(try issues("{query.steps.8.value}").count == 1)
        #expect(try issues("{query.shifts.value}").count == 1)
        #expect(try issues("{query.steps.1.title}").count == 1)
    }

    @Test func unitFormatShowsWorkoutAndSleepFieldsInTheirDisplay() {
        let snapshot = DataSnapshot(points: [
            "query.runs.1.distance": DataPoint(.number(10_000), updatedAt: now),
            "query.night.1.asleep": DataPoint(.number(27_000), updatedAt: now),
        ])
        let context = DataContext(snapshot: snapshot, date: now, locale: Fixtures.german, timeZone: Fixtures.berlin)
        #expect(context.format(key: "query.runs.1.distance", as: .unit) == context.format(.number(10_000), as: .unit, display: .distance))
        #expect(context.format(key: "query.night.1.asleep", as: .unit) == context.format(.number(27_000), as: .duration))
    }
}
