import Foundation
import Testing

struct ReminderQueryTests {
    let calendar = QueryFixtures.calendar
    let now = Fixtures.date("2026-12-18T09:00:00Z")
    let reminders = [
        ReminderItem(title: "Steuer", due: Fixtures.date("2026-12-24T23:00:00Z"), dueHasTime: false, list: "Home", priority: 9,
                     notes: "\n  Belege sammeln\nund abgeben", color: "#FF9500"),
        ReminderItem(title: "Milch", due: Fixtures.date("2026-12-18T16:00:00Z"), dueHasTime: true, list: "Einkauf"),
        ReminderItem(title: "Irgendwann", due: nil, dueHasTime: false, list: "Home"),
        ReminderItem(title: "Rechnung", due: Fixtures.date("2026-12-16T23:00:00Z"), dueHasTime: false, list: "Home", priority: 1),
        ReminderItem(title: "Arzt anrufen", due: Fixtures.date("2026-12-18T08:00:00Z"), dueHasTime: true, list: "Einkauf", priority: 5),
        ReminderItem(title: "Müll", due: nil, dueHasTime: false, list: "Home", completedAt: Fixtures.date("2026-12-17T18:00:00Z")),
        ReminderItem(title: "Alt", due: nil, dueHasTime: false, list: "Home", completedAt: Fixtures.date("2026-12-01T10:00:00Z")),
    ]

    func rows(_ params: [String: QueryValue]) throws -> QueryRows {
        try ReminderQuery(params: params).rows(reminders, at: now, calendar: calendar)
    }

    func titles(_ params: [String: QueryValue]) throws -> [String] {
        try rows(params).rows.compactMap { if case .text(let title)? = $0["title"] { title } else { nil } }
    }

    @Test func openRemindersSortByDueWithOverdueFirstAndUndatedLast() throws {
        #expect(try titles([:]) == ["Rechnung", "Arzt anrufen", "Milch", "Steuer", "Irgendwann"])
        let result = try rows([:])
        #expect(result.total == 5)
        #expect(result.rows[0] == [
            "title": .text("Rechnung"), "due": .date(Fixtures.date("2026-12-16T23:00:00Z")), "days": .number(-1), "overdue": .number(1),
            "list": .text("Home"), "priority": .number(3), "completed": .number(0),
        ])
        #expect(result.rows[1]["overdue"] == .number(1))
        #expect(result.rows[1]["days"] == .number(0))
        #expect(result.rows[2]["overdue"] == .number(0))
        #expect(result.rows[3]["notes"] == .text("Belege sammeln"))
        #expect(result.rows[3]["priority"] == .number(1))
        #expect(result.rows[3]["color"] == .text("#FF9500"))
        #expect(result.rows[3]["days"] == .number(7))
        #expect(result.rows[4]["due"] == nil)
        #expect(result.rows[4]["days"] == nil)
    }

    @Test func aRowHasALocationOnlyWhenTheReminderHasAPlace() throws {
        let places = [ReminderItem(title: "Milch", due: now, dueHasTime: true, list: "Home", location: "Rewe"),
                      ReminderItem(title: "Müll", due: nil, dueHasTime: false, list: "Home")]
        let app = try QueryFixtures.manifest(id: "todo", queries: #"{"todos": {"source": "reminders"}}"#)
        let points = MiniAppQueries.points(for: app, inputs: QueryInputs(reminders: places), at: now, calendar: calendar)
        let context = DataContext(snapshot: DataSnapshot(points: points).forApp("todo"), date: now)
        #expect(TextTemplate.render("{=item('todos', 1, 'location')}", in: context) == "Rewe")
        #expect(try ReminderQuery(params: [:]).rows(places, at: now, calendar: calendar).rows.map { $0["location"] } == [.text("Rewe"), nil])
    }

    @Test func thePlaceIsTheFirstLineOfTheFirstTextThatIsNotBlank() {
        #expect(ReminderData.location(alarmPlaces: [nil, " \n", "\n Rewe \r\nHauptstraße 5", "Büro"], own: "Zuhause") == "Rewe")
        #expect(ReminderData.location(alarmPlaces: [nil, " "], own: " Zuhause\n12345 Ort") == "Zuhause")
        #expect(ReminderData.location(alarmPlaces: ["\t"], own: " \n ") == nil)
        #expect(ReminderData.location(alarmPlaces: [], own: nil) == nil)
    }

    @Test func aTimedReminderOverdueTodayComesBeforeAnAllDayOneDueToday() throws {
        let today = [
            ReminderItem(title: "All day", due: Fixtures.date("2026-12-17T23:00:00Z"), dueHasTime: false, list: "Home"),
            ReminderItem(title: "At eight", due: Fixtures.date("2026-12-18T08:00:00Z"), dueHasTime: true, list: "Home"),
        ]
        let result = try ReminderQuery(params: [:]).rows(today, at: now, calendar: calendar)
        #expect(result.rows.map { $0["title"] } == [.text("At eight"), .text("All day")])
        #expect(result.rows.map { $0["overdue"] } == [.number(1), .number(0)])
    }

    @Test func dueOverdueAndUndatedFilter() throws {
        #expect(try titles(["dueWithinDays": .number(0)]) == ["Rechnung", "Arzt anrufen", "Milch"])
        #expect(try titles(["dueWithinDays": .number(7), "undated": .text("include")]) == ["Rechnung", "Arzt anrufen", "Milch", "Steuer", "Irgendwann"])
        #expect(try titles(["dueWithinDays": .number(6)]) == ["Rechnung", "Arzt anrufen", "Milch"])
        #expect(try titles(["overdue": .text("only")]) == ["Rechnung", "Arzt anrufen"])
        #expect(try titles(["overdue": .text("exclude")]) == ["Milch", "Steuer", "Irgendwann"])
        #expect(try titles(["undated": .text("only")]) == ["Irgendwann"])
        #expect(try titles(["undated": .text("exclude")]) == ["Rechnung", "Arzt anrufen", "Milch", "Steuer"])
    }

    @Test func completedOnesComeAfterTheOpenOnesWithinTheirDays() throws {
        #expect(try titles(["completed": .text("only")]) == ["Müll"])
        #expect(try titles(["completed": .text("only"), "completedWithinDays": .number(30)]) == ["Müll", "Alt"])
        #expect(try titles(["completed": .text("include"), "limit": .number(20)]) == ["Rechnung", "Arzt anrufen", "Milch", "Steuer", "Irgendwann", "Müll"])
        let done = try rows(["completed": .text("only")]).rows[0]
        #expect(done["completed"] == .number(1))
        #expect(done["completedAt"] == .date(Fixtures.date("2026-12-17T18:00:00Z")))
        #expect(try titles(["completed": .text("only"), "completedWithinDays": .number(0)]) == [])
    }

    @Test func listsPriorityTitlesAndLimitFilter() throws {
        #expect(try titles(["lists": .list([.text("home")])]) == ["Rechnung", "Steuer", "Irgendwann"])
        #expect(try titles(["minPriority": .text("high")]) == ["Rechnung"])
        #expect(try titles(["minPriority": .text("medium")]) == ["Rechnung", "Arzt anrufen"])
        #expect(try titles(["minPriority": .text("low")]) == ["Rechnung", "Arzt anrufen", "Steuer"])
        #expect(try titles(["titleExcludes": .list([.text("milch"), .text("STEUER")])]) == ["Rechnung", "Arzt anrufen", "Irgendwann"])
        let matched = try rows(["titleStartsWith": .list([.text("Steuer"), .text("Milch")])])
        #expect(matched.rows.map { $0["matched"] } == [.text("Milch"), .text("Steuer")])
        #expect(try titles(["titleContains": .list([.text("anruf")])]) == ["Arzt anrufen"])
        #expect(try titles(["titleStartsWith": .list([.text("Arzt")]), "titleExcludes": .list([.text("anrufen")])]) == [])
        let limited = try rows(["limit": .number(2)])
        #expect(limited.rows.count == 2)
        #expect(limited.total == 5)
    }

    @Test func defaultListFiltersByTheListNotItsName() throws {
        let reminders = [
            ReminderItem(title: "Mine", due: nil, dueHasTime: false, list: "Erinnerungen", id: "A", inDefaultList: true),
            ReminderItem(title: "Shared", due: nil, dueHasTime: false, list: "Erinnerungen", id: "B"),
        ]
        func titles(_ filter: String?, _ reminders: [ReminderItem]) throws -> [DataValue?] {
            try ReminderQuery(params: filter.map { ["defaultList": .text($0)] } ?? [:]).rows(reminders, at: now, calendar: calendar).rows.map { $0["title"] }
        }
        #expect(try titles("only", reminders) == [.text("Mine")])
        #expect(try titles("exclude", reminders) == [.text("Shared")])
        #expect(try titles(nil, reminders) == [.text("Mine"), .text("Shared")])
        #expect(try titles("only", [reminders[1]]) == [])
    }

    @Test func rowsHoldTheReminderID() throws {
        let item = ReminderItem(title: "Milch", due: nil, dueHasTime: false, list: "Home", id: "4F2A-1")
        #expect(try ReminderQuery(params: [:]).rows([item], at: now, calendar: calendar).rows[0]["id"] == .text("4F2A-1"))
    }

    @Test func badParametersNameTheirField() {
        let cases: [([String: QueryValue], String)] = [
            (["defaultList": .bool(true)], "defaultList"),
            (["dueWithinDays": .number(61)], "dueWithinDays"),
            (["dueWithinDays": .number(-1)], "dueWithinDays"),
            (["overdue": .text("sometimes")], "overdue"),
            (["undated": .bool(true)], "undated"),
            (["completed": .text("yes")], "completed"),
            (["completedWithinDays": .number(61)], "completedWithinDays"),
            (["minPriority": .text("urgent")], "minPriority"),
            (["lists": .list([])], "lists"),
            (["limit": .number(0)], "limit"),
            (["titleContains": .text("Milch")], "titleContains"),
            (["titleMatches": .text("^Milch")], "titleMatches"),
            (["flagged": .bool(true)], "flagged"),
        ]
        func problems(_ params: [String: QueryValue]) -> [String] {
            do {
                _ = try ReminderQuery(params: params)
                return []
            } catch {
                return (error as? QueryProblems)?.problems.map(\.param) ?? ["\(error)"]
            }
        }
        for (params, field) in cases {
            #expect(problems(params) == [field], "\(params)")
        }
    }

    @Test func valuesExpireWhenTheNextReminderBecomesOverdue() throws {
        let app = try QueryFixtures.manifest(id: "todo", queries: #"{"todo": {"source": "reminders"}}"#)
        #expect(app.queryPermissions == [.reminders])
        let points = MiniAppQueries.points(for: app, inputs: QueryInputs(reminders: reminders), at: now, calendar: calendar)
        #expect(points["query@todo.todo.count"]?.value == .number(5))
        #expect(points["query@todo.todo.count"]?.expiresAt == Fixtures.date("2026-12-18T16:00:00Z"))
        #expect(MiniAppQueries.points(for: app, inputs: QueryInputs(events: []), at: now, calendar: calendar).isEmpty)
    }

    @Test func completedRemindersAreReadOnlyForQueriesThatShowThem() throws {
        let open = try ReminderQuery(params: [:]), done = try ReminderQuery(params: ["completed": .text("only"), "completedWithinDays": .number(3)])
        #expect(ReminderQuery.completedSince(for: [open], at: now, calendar: calendar) == nil)
        #expect(ReminderQuery.completedSince(for: [open, done], at: now, calendar: calendar) == Fixtures.date("2026-12-14T23:00:00Z"))
    }

    @Test func validatorAcceptsReminderKeys() throws {
        let manifest = try QueryFixtures.manifest(queries: #"{"shifts": {"source": "reminders", "dueWithinDays": 0, "limit": 3}}"#, widget: #"""
        {"type": "text", "text": "{query.shifts.1.title} {query.shifts.1.due:time} {=item('shifts', 2, 'days') < 0 ? 'overdue' : ''}"}
        """#)
        #expect(MiniAppValidator.issues(in: manifest).isEmpty)
        let wrong = try QueryFixtures.manifest(queries: #"{"shifts": {"source": "reminders"}}"#, widget: #"{"type": "text", "text": "{query.shifts.1.start}"}"#)
        #expect(MiniAppValidator.issues(in: wrong).first?.description.contains(#"reminders queries have no field "start""#) == true)
    }
}

struct BirthdayQueryTests {
    let calendar = QueryFixtures.calendar
    let now = Fixtures.date("2026-12-18T09:00:00Z")
    let birthdays = [
        Birthday(name: "Cy", month: 1, day: 20),
        Birthday(name: "Bob", month: 12, day: 25),
        Birthday(name: "Ada", month: 12, day: 18, year: 1990),
        Birthday(name: "Dee", month: 12, day: 17),
    ]

    func names(_ params: [String: QueryValue]) throws -> [String] {
        try BirthdayQuery(params: params).rows(birthdays, at: now, calendar: calendar).rows
            .compactMap { if case .text(let name)? = $0["name"] { name } else { nil } }
    }

    @Test func birthdaysOfTheNextDaysSoonestFirst() throws {
        #expect(try names([:]) == ["Ada", "Bob"])
        #expect(try names(["days": .number(1)]) == ["Ada"])
        #expect(try names(["days": .number(40)]) == ["Ada", "Bob", "Cy"])
        #expect(try names(["days": .number(366)]) == ["Ada", "Bob", "Cy", "Dee"])
        let result = try BirthdayQuery(params: ["limit": .number(1)]).rows(birthdays, at: now, calendar: calendar)
        #expect(result.rows == [["name": .text("Ada"), "date": .date(Fixtures.date("2026-12-17T23:00:00Z")), "days": .number(0), "age": .number(36)]])
        #expect(result.total == 2)
    }

    @Test func parametersAreChecked() {
        #expect(throws: QueryProblems.self) { try BirthdayQuery(params: ["days": .number(0)]) }
        #expect(throws: QueryProblems.self) { try BirthdayQuery(params: ["days": .number(367)]) }
        #expect(throws: QueryProblems.self) { try BirthdayQuery(params: ["names": .list([.text("Ada")])]) }
    }

    @Test func valuesComeFromTheBirthdaysAndExpireAtMidnight() throws {
        let app = try QueryFixtures.manifest(id: "people", queries: #"{"birthdays": {"source": "birthdays", "days": 14}}"#)
        #expect(app.queryPermissions == [.contacts])
        let points = MiniAppQueries.points(for: app, inputs: QueryInputs(birthdays: birthdays), at: now, calendar: calendar)
        #expect(points["query@people.birthdays.2.name"]?.value == .text("Bob"))
        #expect(points["query@people.birthdays.1.age"]?.value == .number(36))
        #expect(points["query@people.birthdays.2.age"] == nil)
        #expect(points["query@people.birthdays.count"]?.expiresAt == Fixtures.date("2026-12-18T23:00:00Z"))
        #expect(MiniAppQueries.points(for: app, inputs: QueryInputs(), at: now, calendar: calendar).isEmpty)
    }
}
