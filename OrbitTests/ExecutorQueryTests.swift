import Foundation
import Testing

enum ExecutorQueryFixtures {
    static let mails = #"{"mails": {"source": "executor", "path": "tools.inbox.important", "input": {"max": 5}, "rows": "messages", "fields": {"subject": "subject", "from": "from.name", "received": "date"}, "limit": 3}}"#
    static let mailsWidget = #"{"type": "text", "text": "{query.mails.count} {query.mails.1.subject} {query.mails.updated} {query.mails.error}"}"#

    static let mailResult: JSONValue = ["messages": [
        ["subject": "Invoice", "from": ["name": "Anna"], "date": "2026-12-18T08:15:00Z"],
        ["subject": "Trip", "from": ["name": "Ben"], "date": "2026-12-18T07:00:00.250+01:00"],
        ["subject": "Lunch?", "from": ["name": "Cleo"], "date": "yesterday"],
        ["subject": "Old", "from": ["name": "Dan"]],
    ]]

    static func manifest(_ queries: String = mails, widget: String = mailsWidget) throws -> MiniAppManifest {
        try QueryFixtures.manifest(id: "inbox", queries: queries, widget: widget)
    }

    static func query(_ params: [String: QueryValue]) throws -> ExecutorQuery {
        try ExecutorQuery(params: ["path": .text("tools.inbox.important")].merging(params) { _, new in new })
    }
}

struct ExecutorQueryParsingTests {
    @Test func parametersParseWithDefaults() throws {
        let query = try ExecutorQueryFixtures.query([:])
        #expect(query.input == .object([:]))
        #expect(query.refreshMinutes == 30)
        #expect(query.limit == 10)
        #expect(query.rowsPath == nil)
        #expect(query.fieldPaths == nil)
        let full = try #require(try ExecutorQueryFixtures.manifest().parsedQueries["mails"] as? ExecutorQuery)
        #expect(full.rowsPath == ["messages"])
        #expect(full.fieldPaths?["from"] == ["from", "name"])
        #expect(full.limit == 3)
    }

    @Test func badParametersNameTheirField() {
        let cases: [([String: QueryValue], String)] = [
            (["path": .text("inbox.important")], "path"),
            (["path": .text("tools.executor.apps.list")], "path"),
            (["path": .text("tools.a b")], "path"),
            (["input": .list([])], "input"),
            (["input": .object(["text": .text(String(repeating: "x", count: 5000))])], "input"),
            (["refreshMinutes": .number(5)], "refreshMinutes"),
            (["refreshMinutes": .number(1441)], "refreshMinutes"),
            (["rows": .text("data..items")], "rows"),
            (["rows": .text("a.b.c.d.e.f.g.h.i")], "rows"),
            (["fields": .object([:])], "fields"),
            (["fields": .object(["count": .text("n")])], "fields"),
            (["fields": .object(["subject": .number(1)])], "fields"),
            (["limit": .number(21)], "limit"),
            (["days": .number(3)], "days"),
        ]
        for (params, field) in cases {
            let problems = Self.problems(params)
            #expect(problems.contains(field), "\(params) should fail on \(field), got \(problems)")
        }
        #expect(Self.problems([:], path: nil) == ["path"])
    }

    private static func problems(_ params: [String: QueryValue], path: QueryValue? = .text("tools.inbox.important")) -> [String] {
        var all = params
        if all["path"] == nil, let path { all["path"] = path }
        do {
            _ = try ExecutorQuery(params: all)
            return []
        } catch {
            return (error as? QueryProblems)?.problems.map(\.param) ?? []
        }
    }

    @Test func sameToolInputAndShapeShareACacheKey() throws {
        let one = try ExecutorQueryFixtures.query(["input": .object(["b": .number(1), "a": .text("x")]), "refreshMinutes": .number(60)])
        let two = try ExecutorQueryFixtures.query(["input": .object(["a": .text("x"), "b": .number(1)]), "limit": .number(2)])
        let other = try ExecutorQueryFixtures.query(["input": .object(["a": .text("y"), "b": .number(1)])])
        #expect(one.cacheKey == two.cacheKey)
        #expect(one.cacheKey != other.cacheKey)
    }

    @Test func validatorChecksFieldsAndValues() throws {
        #expect(MiniAppValidator.issues(in: try ExecutorQueryFixtures.manifest()).isEmpty)
        let unknown = try ExecutorQueryFixtures.manifest(widget: #"{"type": "text", "text": "{query.mails.1.body}"}"#)
        #expect(MiniAppValidator.issues(in: unknown).contains { $0.message.contains("this query's fields are from, received, subject") })
        let topLevel = try ExecutorQueryFixtures.manifest(widget: #"{"type": "text", "text": "{query.mails.subject}"}"#)
        #expect(MiniAppValidator.issues(in: topLevel).contains { $0.message.contains("only count, total, updated and error") })
        let open = try ExecutorQueryFixtures.manifest(#"{"weather": {"source": "executor", "path": "tools.weather.now"}}"#,
                                                      widget: #"{"type": "text", "text": "{query.weather.temperature} {query.weather.1.summary} {query.weather.updated}"}"#)
        #expect(MiniAppValidator.issues(in: open).isEmpty)
        let slot = try ExecutorQueryFixtures.manifest(widget: #"{"type": "text", "text": "{query.mails.4.subject}"}"#)
        #expect(MiniAppValidator.issues(in: slot).contains { $0.message.contains("slots 1 to 3") })
    }
}

struct ExecutorQueryExtractionTests {
    let now = Fixtures.date("2026-12-18T09:00:00Z")

    @Test func rowsPathAndFieldsShapeTheResult() throws {
        let query = try #require(try ExecutorQueryFixtures.manifest().parsedQueries["mails"] as? ExecutorQuery)
        let result = query.extract(QueryValue(json: ExecutorQueryFixtures.mailResult), at: now)
        #expect(result.total == 4)
        #expect(result.rows.count == 4)
        #expect(result.rows[0] == ["subject": .text("Invoice"), "from": .text("Anna"), "received": .date(Fixtures.date("2026-12-18T08:15:00Z"))])
        #expect(result.rows[1]["received"] == .date(Fixtures.date("2026-12-18T06:00:00.250Z")))
        #expect(result.rows[2]["received"] == .text("yesterday"))
        #expect(result.rows[3]["received"] == nil)
        #expect(result.values.isEmpty)
        #expect(result.updated == now)
    }

    @Test func anObjectIsOneRowAndTopLevelValues() throws {
        let query = try ExecutorQueryFixtures.query([:])
        let value: JSONValue = ["temperature": .double(3.5), "summary": .string(String(repeating: "a", count: 300)), "windy": true,
                                "count": 7, "nested": ["x": 1], "bad-name": 1]
        let result = query.extract(QueryValue(json: value), at: now)
        #expect(result.rows == [["temperature": .number(3.5), "summary": .text(String(repeating: "a", count: 200)), "windy": .number(1), "count": .number(7)]])
        #expect(result.values == ["temperature": .number(3.5), "summary": .text(String(repeating: "a", count: 200)), "windy": .number(1)])
        #expect(result.total == 1)
    }

    @Test func aListResultIsTheRowsAndScalarsReadAsValue() throws {
        let query = try ExecutorQueryFixtures.query([:])
        let result = query.extract(QueryValue(json: ["one", 2]), at: now)
        #expect(result.rows == [["value": .text("one")], ["value": .number(2)]])
    }

    @Test func aMissingListIsAnErrorAndRowsAreCapped() throws {
        let query = try ExecutorQueryFixtures.query(["rows": .text("items")])
        #expect(query.extract(QueryValue(json: ["items": 3]), at: now).error == #"the result has no list at "items""#)
        let many = query.extract(.object(["items": .list((0..<50).map { .object(["n": .number(Double($0)), "text": .text(String(repeating: "x", count: 200))]) })]), at: now)
        #expect(many.total == 50)
        #expect(many.rows.count == 20)
        let huge = query.extract(.object(["items": .list((0..<20).map { _ in .object((0..<20).reduce(into: [:]) { $0["f\($1)"] = .text(String(repeating: "x", count: 200)) }) })]), at: now)
        #expect(huge.rows.count < 20)
        #expect(huge.rows.map(ExecutorQuery.bytes).reduce(0, +) <= ExecutorQuery.maxBytes)
    }

    @Test func pointsCarryUpdatedErrorAndTheLimit() throws {
        let manifest = try ExecutorQueryFixtures.manifest()
        let query = try #require(manifest.parsedQueries["mails"] as? ExecutorQuery)
        var result = query.extract(QueryValue(json: ExecutorQueryFixtures.mailResult), at: now)
        result = result.failed("offline", at: now.addingTimeInterval(3600))
        let snapshot = DataSnapshot(points: MiniAppQueries.points(for: manifest, inputs: QueryInputs(executor: [query.cacheKey: result]),
                                                                  at: now, calendar: QueryFixtures.calendar)).forApp("inbox")
        #expect(snapshot.points["query.mails.count"]?.value == .number(3))
        #expect(snapshot.points["query.mails.total"]?.value == .number(4))
        #expect(snapshot.points["query.mails.3.subject"]?.value == .text("Lunch?"))
        #expect(snapshot.points["query.mails.4.subject"] == nil)
        #expect(snapshot.points["query.mails.updated"]?.value == .date(now))
        #expect(snapshot.points["query.mails.error"]?.value == .text("offline"))
        #expect(MiniAppQueries.points(for: manifest, inputs: QueryInputs(), at: now, calendar: QueryFixtures.calendar).isEmpty)
    }
}

struct ExecutorQueryDateTests {
    struct Index: Decodable {
        struct Case: Decodable { var text: String; var date: String? }
        var cases: [Case]
    }

    /// The shared cases in docs/fixtures/executor-dates.json, which the Executor app's tests check too.
    @Test func textsReadAsDatesOnlyInTheSharedForm() throws {
        let cases = try JSONDecoder().decode(Index.self, from: Data(contentsOf: Fixtures.docURL("fixtures/executor-dates.json"))).cases
        for item in cases {
            let read = ExecutorQuery.date(item.text).map { ($0.timeIntervalSince1970 * 1000).rounded() }
            let expected = item.date.map { (Fixtures.date($0).timeIntervalSince1970 * 1000).rounded() }
            #expect(read == expected, "\(item.text)")
        }
    }
}
