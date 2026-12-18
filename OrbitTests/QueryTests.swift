import Foundation
import Testing

enum QueryFixtures {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return calendar
    }()

    static func manifest(id: String = "shift-plan", queries: String, widget: String = #"{"type": "text", "text": "{query.shifts.count}"}"#) throws -> MiniAppManifest {
        let json = """
        {"formatVersion": 2, "id": "\(id)", "name": "Shifts", "symbol": "calendar", "version": 1, "dataBindings": [],
         "queries": \(queries), "widgets": {"systemSmall": \(widget)}}
        """
        return try MiniAppManifest.decode(Data(json.utf8))
    }

    static func event(_ title: String, _ start: String, _ end: String, allDay: Bool = false, calendar: String = "Work",
                      location: String? = nil) -> CalendarEvent {
        CalendarEvent(title: title, start: Fixtures.date(start), end: Fixtures.date(end), isAllDay: allDay,
                      location: location, calendar: calendar, color: "#34C759")
    }

    static func query(_ params: [String: QueryValue]) throws -> CalendarQuery {
        try CalendarQuery(params: params)
    }
}

struct QueryParsingTests {
    @Test func queriesDecodeAndEncodeWithTheirParameters() throws {
        let manifest = try QueryFixtures.manifest(queries: #"{"shifts": {"source": "calendar", "days": 30, "calendars": ["Lisa"], "allDay": "exclude"}}"#)
        let query = try #require(manifest.queries?["shifts"])
        #expect(query.source == "calendar")
        #expect(query.params == ["days": .number(30), "calendars": .list([.text("Lisa")]), "allDay": .text("exclude")])
        let again = try MiniAppManifest.decode(manifest.encoded())
        #expect(again == manifest)
        let parsed = try #require(manifest.parsedQueries["shifts"] as? CalendarQuery)
        #expect(parsed.days == 30)
        #expect(parsed.calendars == ["lisa"])
        #expect(parsed.allDay == .exclude)
        #expect(parsed.limit == 8)
        #expect(parsed.startsFrom == .now)
        #expect(manifest.queryPermissions == [.calendar])
    }

    @Test func defaultsApplyWithoutParameters() throws {
        let query = try QueryFixtures.query([:])
        #expect(query.days == 14)
        #expect(query.calendars == nil)
        #expect(query.titleStartsWith == nil)
        #expect(query.allDay == .include)
    }

    @Test func badParametersNameTheirField() {
        let cases: [([String: QueryValue], String)] = [
            (["days": .number(0)], "days"),
            (["days": .number(61)], "days"),
            (["days": .number(2.5)], "days"),
            (["limit": .number(21)], "limit"),
            (["allDay": .text("sometimes")], "allDay"),
            (["startsFrom": .text("tomorrow")], "startsFrom"),
            (["calendars": .text("Work")], "calendars"),
            (["calendars": .list([])], "calendars"),
            (["calendars": .list([.number(1)])], "calendars"),
            (["titleStartsWith": .text("Früh")], "titleStartsWith"),
            (["titleContains": .list(Array(repeating: .text("a"), count: 21))], "titleContains"),
            (["titleExcludes": .list([.text(String(repeating: "a", count: 41))])], "titleExcludes"),
            (["titleMatches": .text("^Früh")], "titleMatches"),
            (["title": .text("Früh")], "title"),
        ]
        func problems(_ params: [String: QueryValue]) -> [String] {
            do {
                _ = try CalendarQuery(params: params)
                return []
            } catch {
                return (error as? QueryProblems)?.problems.map(\.param) ?? ["\(error)"]
            }
        }
        for (params, field) in cases {
            #expect(problems(params) == [field], "\(params)")
        }
    }
}

struct QueryTextTests {
    struct Case: Decodable {
        var title: String
        var query: [String: [String]]
        var passes: Bool
        var matched: String?
    }

    /// The shared cases in docs/fixtures/title-filters.json, which the Executor app's tests check too.
    @Test func titleFiltersFoldCaseAndAccentsAndMatchWholeWordsAtTheStart() throws {
        struct Index: Decodable { var cases: [Case] }
        let cases = try JSONDecoder().decode(Index.self, from: Data(contentsOf: Fixtures.docURL("fixtures/title-filters.json"))).cases
        #expect(cases.count > 20)
        for item in cases {
            let query = try CalendarQuery(params: item.query.mapValues { .list($0.map(QueryValue.text)) })
            let result = query.match(item.title)
            #expect(result.passes == item.passes, "\(item.title)")
            #expect(result.matched == item.matched, "\(item.title)")
        }
    }

    @Test func entriesOfOnlyWhiteSpaceAndAccentsAreRejectedInEverySource() throws {
        struct Index: Decodable { var empty: [String] }
        let empty = try JSONDecoder().decode(Index.self, from: Data(contentsOf: Fixtures.docURL("fixtures/title-filters.json"))).empty
        #expect(empty.count >= 3)
        for source in ["calendar", "reminders"] {
            for param in ["titleStartsWith", "titleContains", "titleExcludes"] {
                for entry in empty {
                    let query = MiniAppQuery(source: source, params: [param: .list([.text("Früh"), .text(entry)])])
                    guard case .failure(let failure) = MiniAppQueries.parse(query) else {
                        Issue.record("\(source) \(param) \(entry.unicodeScalars.map(\.value)) passes")
                        continue
                    }
                    #expect(failure.problems.map(\.param) == [param])
                    #expect(failure.problems.map(\.message) == [QueryParams.emptyTitleEntry])
                }
            }
        }
    }

    @Test func entriesAreAtMost40CodePoints() {
        let emoji = String(repeating: "👩‍💻", count: 10)
        #expect(emoji.unicodeScalars.count == 30)
        #expect((try? CalendarQuery(params: ["titleContains": .list([.text(emoji)])])) != nil)
        #expect((try? CalendarQuery(params: ["titleContains": .list([.text(String(repeating: "a", count: 41))])])) == nil)
    }
}

struct QueryValidationTests {
    func issues(_ queries: String, widget: String = #"{"type": "text", "text": "{query.shifts.count}"}"#) throws -> [String] {
        MiniAppValidator.issues(in: try QueryFixtures.manifest(queries: queries, widget: widget)).map(\.description)
    }

    let shifts = #"{"shifts": {"source": "calendar", "limit": 3, "titleStartsWith": ["Früh", "Spät", "Nacht", "Bereitschaft", "S3P", "T4P"]}}"#

    @Test func aCalendarQueryAndItsKeysPass() throws {
        let widget = #"""
        {"type": "vstack", "children": [
          {"type": "text", "text": "{query.shifts.1.matched} {query.shifts.1.start:time} {query.shifts.total}"},
          {"type": "number", "value": "query.shifts.count"},
          {"type": "switch", "value": "query.shifts.1.matched", "cases": {"Früh": {"type": "text", "text": "early"}}},
          {"type": "repeat", "count": "=query.shifts.count", "item":
            {"type": "text", "text": "{=item('shifts', index + 1, 'title')} {=format(item('shifts', index + 1, 'start'), 'time')}",
             "when": "=has('query.shifts.1.title') and item('shifts', index + 1, 'days') >= 0"}}
        ]}
        """#
        #expect(try issues(shifts, widget: widget) == [])
    }

    @Test func badParametersAndNamesAreReported() throws {
        #expect(try issues(#"{"shifts": {"source": "calendar", "days": 90}}"#) == ["queries.shifts.days: must be a whole number from 1 to 60"])
        #expect(try issues(#"{"shifts": {"source": "mail"}}"#) == ["queries.shifts.source: must be one of calendar, health, workouts, sleep, reminders, birthdays, executor"])
        #expect(try issues(#"{"shifts": {"days": 3}}"#) == [#"queries.shifts: missing required field "source""#])
        #expect(try issues(#"{"shifts": {"source": "calendar", "titleContains": "zahn"}}"#)
            == ["queries.shifts.titleContains: must be a list of 1 to 20 texts"])
        let names = (0...10).map { "\"q\($0)\": {\"source\": \"calendar\"}" }.joined(separator: ", ")
        #expect(try issues("{\(names), \"shifts\": {\"source\": \"calendar\"}}") == ["queries: at most 10 queries"])
        #expect(try issues(#"{"shifts": {"source": "calendar"}, "Bad-Name": {"source": "calendar"}}"#)
            == ["queries.Bad-Name: name must match ^[a-z][A-Za-z0-9]{0,31}$"])
    }

    @Test func keysMustFitTheirQuery() throws {
        func widget(_ text: String) -> String { #"{"type": "text", "text": "\#(text)"}"# }
        #expect(try issues(shifts, widget: widget("{query.other.count}")) == [#"widgets.systemSmall.text: query "other" is not declared in queries"#])
        #expect(try issues(shifts, widget: widget("{query.shifts.4.title}"))
            == [#"widgets.systemSmall.text: "query.shifts.4.title": query "shifts" has slots 1 to 3 (its limit)"#])
        #expect(try issues(shifts, widget: widget("{query.shifts.1.name}")).first?.contains(#"calendar queries have no field "name""#) == true)
        #expect(try issues(shifts, widget: widget("{query.shifts.title}")).first?.contains("unknown data key") == true)
        #expect(try issues(shifts, widget: widget("{=item('shifts', 1, 'name')}")).first?.contains(#"no field "name""#) == true)
        #expect(try issues(shifts, widget: widget("{=item('shifts', 'one', 'title')}"))
            == ["widgets.systemSmall.text: item() argument 2 must be a number, not text"])
        #expect(try issues(shifts, widget: widget("{=item('shifts', 1, text(1))}")).first?.contains("item() takes a query name and a field in quotes") == true)
        #expect(try issues(shifts, widget: #"{"type": "number", "value": "query.shifts.1.title"}"#)
            == [#"widgets.systemSmall.value: "query.shifts.1.title" is not a number"#])
        #expect(try issues(shifts, widget: #"{"type": "number", "value": "=item('shifts', 1, 'start') + 1"}"#).isEmpty == false)
    }

    @Test func queryKeysAreNotDataBindings() throws {
        var manifest = try QueryFixtures.manifest(queries: shifts)
        manifest.dataBindings = ["query.shifts.count"]
        #expect(MiniAppValidator.issues(in: manifest).map(\.description) == [#"dataBindings[0]: unknown data key "query.shifts.count""#])
    }
}

struct CalendarQueryTests {
    let calendar = QueryFixtures.calendar
    let now = "2026-12-18T09:00:00Z"
    let events = [
        QueryFixtures.event("Früh 6:00 - 13:30 Uhr", "2026-12-18T05:00:00Z", "2026-12-18T12:30:00Z", calendar: "Lisa"),
        QueryFixtures.event("Urlaub", "2026-12-17T23:00:00Z", "2026-12-18T23:00:00Z", allDay: true, calendar: "Lisa"),
        QueryFixtures.event("Frühstück", "2026-12-18T07:00:00Z", "2026-12-18T08:00:00Z", calendar: "Lisa"),
        QueryFixtures.event("S3P 17:00 - 0:30 Uhr", "2026-12-19T16:00:00Z", "2026-12-19T23:30:00Z", calendar: "Lisa"),
        QueryFixtures.event("Spät", "2026-12-20T13:00:00Z", "2026-12-20T21:00:00Z", calendar: "lisa"),
        QueryFixtures.event("Zahnarzt", "2026-12-19T09:00:00Z", "2026-12-19T10:00:00Z", calendar: "Home", location: "Praxis"),
        QueryFixtures.event("Nacht", "2027-01-05T21:00:00Z", "2027-01-06T05:00:00Z", calendar: "Lisa"),
    ]
    let shifts = QueryValue.list(["Früh", "Spät", "Nacht", "Bereitschaft", "S3P", "T4P"].map(QueryValue.text))

    func rows(_ params: [String: QueryValue], at date: String? = nil) throws -> QueryRows {
        try QueryFixtures.query(params).rows(events, at: Fixtures.date(date ?? now), calendar: calendar)
    }

    func titles(_ result: QueryRows) -> [String] {
        result.rows.compactMap { if case .text(let title)? = $0["title"] { title } else { nil } }
    }

    @Test func titleStartsWithKeepsShiftsAndNamesTheirKind() throws {
        let result = try rows(["titleStartsWith": shifts])
        #expect(titles(result) == ["Früh 6:00 - 13:30 Uhr", "S3P 17:00 - 0:30 Uhr", "Spät"])
        #expect(result.rows.map { $0["matched"] } == [.text("Früh"), .text("S3P"), .text("Spät")])
        #expect(result.rows[0]["days"] == .number(0))
        #expect(result.rows[1]["days"] == .number(1))
        #expect(result.rows[0]["start"] == .date(Fixtures.date("2026-12-18T05:00:00Z")))
        #expect(result.rows[0]["allDay"] == .number(0))
        #expect(result.rows[0]["calendar"] == .text("Lisa"))
        #expect(result.total == 3)
    }

    @Test func runningEventsStayAndEndedOnesLeaveUnlessFromToday() throws {
        #expect(titles(try rows(["days": .number(2)])) == ["Urlaub", "Früh 6:00 - 13:30 Uhr", "Zahnarzt", "S3P 17:00 - 0:30 Uhr"])
        #expect(titles(try rows(["days": .number(1), "startsFrom": .text("today")])) == ["Urlaub", "Früh 6:00 - 13:30 Uhr", "Frühstück"])
        #expect(titles(try rows(["days": .number(1)], at: "2026-12-18T13:00:00Z")) == ["Urlaub"])
    }

    @Test func excludesCalendarsAllDayAndLimitFilter() throws {
        #expect(titles(try rows(["titleExcludes": .list([.text("früh")])])).contains { $0.hasPrefix("Früh") } == false)
        #expect(titles(try rows(["calendars": .list([.text("home")])])) == ["Zahnarzt"])
        #expect(titles(try rows(["allDay": .text("only")])) == ["Urlaub"])
        #expect(titles(try rows(["allDay": .text("exclude")])).contains("Urlaub") == false)
        let limited = try rows(["limit": .number(2)])
        #expect(titles(limited) == ["Urlaub", "Früh 6:00 - 13:30 Uhr"])
        #expect(limited.total == 5)
        #expect(titles(try rows(["days": .number(60), "titleContains": .list([.text("NACHT")])])) == ["Nacht"])
        #expect(try rows(["titleExcludes": .list([.text("früh")])]).rows[0]["matched"] == nil)
        #expect(try rows(["calendars": .list([.text("Home")])]).rows[0]["location"] == .text("Praxis"))
    }

    @Test func valuesExpireWhenTheNextEventStartsOrEnds() throws {
        let manifest = try QueryFixtures.manifest(queries: #"{"shifts": {"source": "calendar"}}"#)
        let points = MiniAppQueries.points(for: manifest, inputs: QueryInputs(events: events), at: Fixtures.date(now), calendar: calendar)
        #expect(points["query@shift-plan.shifts.count"]?.value == .number(5))
        #expect(points["query@shift-plan.shifts.count"]?.expiresAt == Fixtures.date("2026-12-18T12:30:00Z"))
        #expect(MiniAppQueries.points(for: manifest, inputs: QueryInputs(), at: Fixtures.date(now), calendar: calendar).isEmpty)
    }

    @Test func windowCoversTheLongestQuery() throws {
        let short = try QueryFixtures.query(["days": .number(3)]), long = try QueryFixtures.query(["days": .number(40)])
        let window = try #require(CalendarQuery.window(for: [short, long], at: Fixtures.date(now), calendar: calendar))
        #expect(window.start == Fixtures.date("2026-12-17T23:00:00Z"))
        #expect(window.end == Fixtures.date("2027-01-26T23:00:00Z"))
        #expect(CalendarQuery.window(for: [], at: Fixtures.date(now), calendar: calendar) == nil)
    }
}

struct QueryResolutionTests {
    let calendar = QueryFixtures.calendar
    let now = Fixtures.date("2026-12-18T09:00:00Z")
    let events = [
        QueryFixtures.event("Früh 6:00 - 13:30 Uhr", "2026-12-18T05:00:00Z", "2026-12-18T12:30:00Z"),
        QueryFixtures.event("Spät 13:00 - 21:00 Uhr", "2026-12-19T12:00:00Z", "2026-12-19T20:00:00Z"),
        QueryFixtures.event("Zahnarzt", "2026-12-19T09:00:00Z", "2026-12-19T10:00:00Z"),
    ]

    func snapshot(_ apps: [MiniAppManifest]) -> DataSnapshot {
        var snapshot = DataSnapshot(points: ["health.steps.today": DataPoint(.number(5), updatedAt: now)])
        snapshot.replace([.queries: MiniAppQueries.points(for: apps, inputs: QueryInputs(events: events), at: now, calendar: calendar)])
        return snapshot
    }

    @Test func keysTemplatesAndItemReadTheAppsRows() throws {
        let app = try QueryFixtures.manifest(queries: #"{"shifts": {"source": "calendar", "titleStartsWith": ["Früh", "Spät"]}}"#)
        let context = DataContext(snapshot: snapshot([app]).forApp(app.id), date: now, locale: Fixtures.german, timeZone: Fixtures.berlin)
        #expect(context.value(for: "query.shifts.count") == .number(2))
        #expect(context.value(for: "health.steps.today") == .number(5))
        #expect(try TextTemplate("{query.shifts.1.matched} ab {query.shifts.1.start:time}").parts.count == 3)
        let item = try MiniAppExpression("=item('shifts', index + 1, 'matched')")
        #expect(item.evaluate(in: context.with(index: 1)) == .text("Spät"))
        #expect(item.evaluate(in: context.with(index: 2)) == nil)
        #expect(try MiniAppExpression("=item('shifts', 1.5, 'matched')").evaluate(in: context) == nil)
        #expect(try MiniAppExpression("=has('query.shifts.2.title')").evaluate(in: context) == .bool(true))
        #expect(try MiniAppExpression("=item('shifts', 1, 'start')").evaluate(in: context) == .date(Fixtures.date("2026-12-18T05:00:00Z")))
        #expect(context.number(.expression(try MiniAppExpression("=query.shifts.count"))) == 2)
    }

    @Test func appsWithTheSameQueryNameKeepTheirOwnValues() throws {
        let shifts = try QueryFixtures.manifest(id: "shifts", queries: #"{"list": {"source": "calendar", "titleStartsWith": ["Früh", "Spät"]}}"#)
        let dentist = try QueryFixtures.manifest(id: "dentist", queries: #"{"list": {"source": "calendar", "titleContains": ["zahn"]}}"#)
        let snapshot = snapshot([shifts, dentist])
        #expect(snapshot.points["query.list.count"] == nil)
        #expect(DataContext(snapshot: snapshot.forApp("shifts"), date: now).value(for: "query.list.count") == .number(2))
        #expect(DataContext(snapshot: snapshot.forApp("dentist"), date: now).value(for: "query.list.count") == .number(1))
        #expect(DataContext(snapshot: snapshot.forApp("dentist"), date: now).value(for: "query.list.1.title") == .text("Zahnarzt"))
        #expect(DataContext(snapshot: snapshot.forApp("other"), date: now).value(for: "query.list.count") == nil)
        #expect(snapshot.keepingQueries(of: "dentist").points.keys.allSatisfy { !$0.hasPrefix("query@shifts.") })
        #expect(MiniAppQueries.app(ofStoredKey: "query@dentist.list.count") == "dentist")
    }

    @Test func sampleValuesUnderLocalKeysStay() {
        let local = DataSnapshot(points: ["query.list.count": DataPoint(.number(3), updatedAt: now)])
        #expect(local.forApp("any").points["query.list.count"]?.value == .number(3))
    }
}
