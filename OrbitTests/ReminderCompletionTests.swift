import Foundation
import Testing

struct ReminderCompletionTests {
    let calendar = QueryFixtures.calendar
    let now = Fixtures.date("2026-12-18T09:00:00Z")
    let milk = ReminderItem(title: "Milch", due: Fixtures.date("2026-12-18T16:00:00Z"), dueHasTime: true, list: "Home", id: "milk")
    let call = ReminderItem(title: "Arzt", due: Fixtures.date("2026-12-18T08:00:00Z"), dueHasTime: true, list: "Home", id: "call")
    let someday = ReminderItem(title: "Irgendwann", due: nil, dueHasTime: false, list: "Home", id: "someday")

    func done(_ item: ReminderItem, id: String? = nil) -> ReminderItem {
        var item = item
        item.completedAt = now
        item.id = id ?? item.id
        return item
    }

    func completion(_ item: ReminderItem, shownAfter delay: TimeInterval? = 0) -> ReminderCompletion {
        ReminderCompletion(item: item, completedAt: now, shownAt: delay.map { now.addingTimeInterval($0) })
    }

    func repeating(_ item: ReminderItem) -> (next: ReminderItem, completion: ReminderCompletion) {
        var next = item
        next.due = item.due?.addingTimeInterval(86_400)
        var completion = completion(item)
        completion.series = .init(copyID: "copy", moved: .init(due: next.due, dueHasTime: true, alarms: [], rules: []), alarms: [])
        return (next, completion)
    }

    func rows(_ reminders: [ReminderItem], _ completions: [ReminderCompletion], _ params: [String: QueryValue] = [:],
              after seconds: TimeInterval = 0) throws -> QueryRows {
        try ReminderQuery(params: params).rows(reminders, completions: completions, at: now.addingTimeInterval(seconds), calendar: calendar)
    }

    func ids(_ result: QueryRows) -> [String] {
        result.rows.compactMap { if case .text(let id)? = $0["id"] { id } else { nil } }
    }

    @Test func aCompletedRowKeepsItsPlaceUntilItsTimeIsUp() throws {
        let kept = try rows([milk, someday], [completion(call)])
        #expect(ids(kept) == ["call", "milk", "someday"])
        #expect(kept.rows.map { $0["completed"] } == [.number(1), .number(0), .number(0)])
        #expect(kept.rows[0]["completedAt"] == .date(now))
        #expect(kept.rows[0]["overdue"] == .number(0))
        #expect(kept.total == 3)
        #expect(ids(try rows([milk, someday], [completion(call)], after: 5.9)) == ["call", "milk", "someday"])
        #expect(ids(try rows([milk, someday], [completion(call)], after: 6)) == ["milk", "someday"])
    }

    @Test func theRowDrawsACheckWhileItIsCompleted() throws {
        let icon = try JSONDecoder().decode(MiniAppNode.self, from: Data(#"""
        {"type": "switch", "value": "=item('todo', 1, 'completed')", "completeReminder": "=item('todo', 1, 'id')",
         "cases": {"1": {"type": "symbol", "name": "checkmark.circle.fill"}}, "default": {"type": "symbol", "name": "circle"}}
        """#.utf8))
        guard case .switch(let choice) = icon.content else { Issue.record("no switch"); return }
        for (seconds, check, due) in [(0.0, true, call.due), (6, false, milk.due)] {
            let app = try QueryFixtures.manifest(id: "todo", queries: #"{"todo": {"source": "reminders"}}"#), date = now.addingTimeInterval(seconds)
            let points = MiniAppQueries.points(for: app, inputs: QueryInputs(reminders: [milk], completions: [completion(call)]), at: date, calendar: calendar)
            let context = DataContext(snapshot: DataSnapshot(points: points).forApp("todo"), date: date)
            #expect((choice.selected(in: context) == choice.cases["1"]) == check)
            #expect(icon.tap(in: context) == .completeReminder(id: check ? "call" : "milk", due: due, completed: check))
        }
    }

    @Test func aCompletedRowPassesTheQuerysFilters() throws {
        #expect(ids(try rows([], [completion(someday), completion(milk)], ["undated": .text("exclude")])) == ["milk"])
        #expect(ids(try rows([], [completion(milk)], ["lists": .list([.text("Work")])])).isEmpty)
    }

    @Test func aCompletedRowAppearsOnce() throws {
        let current = [someday, done(milk)], kept = [completion(milk)]
        #expect(ids(try rows(current, kept, ["completed": .text("include")])) == ["milk", "someday"])
        #expect(ids(try rows(current, kept, ["completed": .text("include")], after: 6)) == ["someday", "milk"])
        #expect(ids(try rows(current, kept, ["completed": .text("only")])) == ["milk"])
    }

    @Test func aRepeatingReminderShowsTheCompletedOccurrenceThenTheNextOne() throws {
        let (next, completion) = repeating(milk)
        let current = [next, done(milk, id: "copy")]
        let kept = try rows(current, [completion], ["completed": .text("include")])
        #expect(ids(kept) == ["milk"])
        #expect(kept.rows[0]["due"] == milk.due.map(DataValue.date))
        #expect(kept.rows[0]["completed"] == .number(1))
        let later = try rows([next], [completion], after: 6)
        #expect(later.rows.map { $0["due"] } == [next.due.map(DataValue.date)])
        #expect(later.rows.map { $0["completed"] } == [.number(0)])
        #expect(ids(try rows(current, [completion], ["completed": .text("only")])) == ["copy"])
    }

    @Test func everyCompletedRowEndsAtItsOwnTimelineEntry() throws {
        let completions = [completion(call, shownAfter: 1), completion(milk, shownAfter: 3)]
        let app = try QueryFixtures.manifest(id: "todo", queries: #"{"todo": {"source": "reminders"}}"#)
        var date = now, entries: [(TimeInterval, DataValue?)] = []
        while entries.count < 3 {
            let points = MiniAppQueries.points(for: app, inputs: QueryInputs(reminders: [someday], completions: completions), at: date, calendar: calendar)
            let snapshot = DataSnapshot(points: points)
            entries.append((date.timeIntervalSince(now), snapshot.forApp("todo").points["query.todo.count"]?.value))
            date = try #require(snapshot.nextSystemChange(after: date))
        }
        #expect(entries.map(\.0) == [0, 7, 9])
        #expect(entries.map(\.1) == [.number(3), .number(2), .number(1)])
        #expect(date == calendar.startOfDay(for: now).addingTimeInterval(86_400))
    }

    func effect(_ id: String, due: Date?, completed: Bool = false, now current: ReminderItem?, _ recent: [ReminderCompletion] = [],
                after seconds: TimeInterval = 0) -> ReminderTapEffect {
        .of(id: id, due: due, completed: completed, reminder: current, recent: recent, at: now.addingTimeInterval(seconds))
    }

    @Test func aTapCompletesOnlyTheOpenReminderItShows() {
        #expect(effect("milk", due: milk.due, now: milk) == .complete)
        #expect(effect("someday", due: nil, now: someday) == .complete)
        #expect(effect("milk", due: milk.due, now: done(milk)) == .refresh)
        #expect(effect("milk", due: milk.due, now: repeating(milk).next) == .refresh)
        #expect(effect("milk", due: milk.due, now: nil) == .refresh)
        #expect(effect("milk", due: milk.due, completed: true, now: milk) == .refresh)
    }

    @Test func aSecondTapInTimeUndoes() {
        let kept = completion(milk)
        #expect(effect("milk", due: milk.due, completed: true, now: done(milk), [kept], after: 4) == .undo(kept))
        #expect(effect("milk", due: milk.due, now: done(milk), [kept], after: 0.2) == .undo(kept))
        let (next, series) = repeating(milk)
        #expect(effect("milk", due: milk.due, completed: true, now: next, [series], after: 4) == .undo(series))
        #expect(effect("copy", due: milk.due, completed: true, now: done(milk, id: "copy"), [series], after: 4) == .undo(series))
        #expect(effect("milk", due: next.due, now: next, [series], after: 4) == .refresh)
    }

    @Test func aTapDrawsTheRowAsTheQueryHasItAfterwards() throws {
        let allDay = ReminderItem(title: "Heute", due: calendar.startOfDay(for: now), dueHasTime: false, list: "Home", id: "today")
        let app = try QueryFixtures.manifest(id: "todo", queries: #"{"todo": {"source": "reminders"}, "all": {"source": "reminders", "completed": "include"}}"#)
        func context(_ reminders: [ReminderItem], _ completions: [ReminderCompletion]) -> DataContext {
            let points = MiniAppQueries.points(for: app, inputs: QueryInputs(reminders: reminders, completions: completions), at: now, calendar: calendar)
            return DataContext(snapshot: DataSnapshot(points: points).forApp("todo"), date: now, timeZone: calendar.timeZone)
        }
        let all = [call, allDay, milk, someday]
        for item in all {
            let id = try #require(item.id), others = all.filter { $0 != item }
            let open = context(all, []), completed = context(others, [completion(item)])
            #expect(open.settingReminder(id, completed: true).snapshot.points.mapValues(\.value) == completed.snapshot.points.mapValues(\.value))
            #expect(completed.settingReminder(id, completed: false).snapshot.points.mapValues(\.value) == open.snapshot.points.mapValues(\.value))
        }
    }

    @Test func anEditOfTheScheduleRefusesTheUndo() throws {
        let moved = ReminderCompletion.Schedule(
            due: milk.due, dueHasTime: true, start: milk.due,
            alarms: [.init(date: milk.due, offset: 0), .init(offset: -600), .init(offset: -600)],
            rules: [.init(frequency: 0, interval: 1, occurrences: 2)])
        func edited(_ edit: (inout ReminderCompletion.Schedule) -> Void) -> Bool {
            var current = moved
            edit(&current)
            return !current.isSame(as: moved)
        }
        let stored = try JSONDecoder().decode(ReminderCompletion.Schedule.self, from: JSONEncoder().encode(moved))
        #expect(stored.isSame(as: moved))
        #expect(!edited { $0.alarms.reverse() })
        #expect(edited { $0.alarms.append(.init(offset: -3600)) })
        #expect(edited { $0.alarms.removeLast() })
        #expect(edited { $0.alarms[1] = $0.alarms[0] })
        #expect(edited { $0.rules = [.init(frequency: 1, interval: 1)] })
        #expect(edited { $0.rules[0].occurrences = 3 })
        #expect(edited { $0.rules = [] })
        #expect(edited { $0.due = nil })
        #expect(edited { $0.dueHasTime = false })
        #expect(edited { $0.start = nil })
    }

    @Test func onlyASingleNewCopyIsTheCompletedOne() {
        let copy = done(milk, id: "copy"), twin = done(milk, id: "twin"), other = done(call)
        #expect(ReminderCompletion.copy(of: milk, in: [other, copy], earlier: []) == copy)
        #expect(ReminderCompletion.copy(of: milk, in: [twin, copy], earlier: ["twin"]) == copy)
        #expect(ReminderCompletion.copy(of: milk, in: [twin, copy], earlier: []) == nil)
        #expect(ReminderCompletion.copy(of: milk, in: [other], earlier: []) == nil)
    }

    @Test func aTapAfterTheTimeOnlyRefreshes() {
        let (next, series) = repeating(milk)
        #expect(effect("milk", due: milk.due, completed: true, now: done(milk), [completion(milk)], after: 7) == .refresh)
        #expect(effect("milk", due: milk.due, completed: true, now: next, [series], after: 7) == .refresh)
        #expect(effect("milk", due: milk.due, now: next, [series], after: 7) == .refresh)
    }

    @Test func theTimeStartsWhenAWidgetFirstShowsTheCompletion() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "completions-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ReminderCompletionStore(url: url)
        try store.add(completion(milk, shownAfter: nil))
        #expect(try store.show(at: now.addingTimeInterval(2)).map(\.hiddenAt) == [now.addingTimeInterval(8)])
        var second = completion(call, shownAfter: nil)
        second.completedAt = now.addingTimeInterval(3)
        try store.add(second)
        #expect(try store.show(at: now.addingTimeInterval(4)).map(\.hiddenAt) == [8, 10].map(now.addingTimeInterval))
        #expect(try store.recent(at: now.addingTimeInterval(9)).map(\.item) == [call])
        try store.remove(second, at: now.addingTimeInterval(9))
        #expect(try JSONDecoder().decode([ReminderCompletion].self, from: Data(contentsOf: url)).isEmpty)
    }

    @Test func aCompletionStoredWithoutALocationStillDecodes() throws {
        let stored = #"[{"item":{"title":"Milch","dueHasTime":false,"list":"Home","priority":0,"id":"milk","inDefaultList":true},"completedAt":0}]"#
        let item = try #require(JSONDecoder().decode([ReminderCompletion].self, from: Data(stored.utf8)).first).item
        #expect(item == ReminderItem(title: "Milch", due: nil, dueHasTime: false, list: "Home", id: "milk", inDefaultList: true))
    }

    @Test func aCompletionNoWidgetShowsIsForgotten() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "completions-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ReminderCompletionStore(url: url)
        try store.add(completion(milk, shownAfter: nil))
        #expect(try store.show(at: now.addingTimeInterval(60)).isEmpty)
    }
}
