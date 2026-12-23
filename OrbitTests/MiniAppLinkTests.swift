import Foundation
import Testing

struct MiniAppLinkTests {
    private func node(_ json: String) throws -> MiniAppNode {
        try JSONDecoder().decode(MiniAppNode.self, from: Data(json.utf8))
    }

    @Test func decodesLiteralAndComputedLinks() throws {
        let literal = try node(#"{"type": "text", "text": "x", "link": "https://example.com"}"#)
        #expect(literal.link == .url("https://example.com"))
        let computed = try node(#"{"type": "text", "text": "x", "link": "=calendarURL(calendar.next.start)"}"#)
        guard case .computed(let expression)? = computed.link else { Issue.record("not computed"); return }
        #expect(expression.error == nil)
        let encoded = try JSONEncoder().encode(computed)
        #expect(try JSONDecoder().decode(MiniAppNode.self, from: encoded).link == computed.link)
    }

    @Test func aLinkThatIsNotTextIsUnreadable() throws {
        let decoded = try node(#"{"type": "text", "text": "x", "link": 12}"#)
        #expect(decoded.link == nil)
        #expect(decoded.unreadable == ["link"])
    }

    @Test func opensOnlyTheSchemesOpenURLOpens() {
        #expect(MiniAppLink.allowed("calshow:819102615")?.absoluteString == "calshow:819102615")
        #expect(MiniAppLink.allowed("x-apple-reminderkit://REMCDReminder/4F2A-1") != nil)
        #expect(MiniAppLink.allowed("weather://")?.absoluteString == "weather://")
        #expect(MiniAppLink.allowed("https://example.com/a?b=c") != nil)
        #expect(MiniAppLink.allowed(" tel:+4912345 ") != nil)
        #expect(MiniAppLink.allowed("javascript:alert(1)") == nil)
        #expect(MiniAppLink.allowed("shortcuts://run-shortcut?name=x") == nil)
        #expect(MiniAppLink.allowed("file:///etc/passwd") == nil)
        #expect(MiniAppLink.allowed("https:///no-host") == nil)
        #expect(MiniAppLink.allowed("no scheme") == nil)
        #expect(MiniAppLink.allowed("https://example.com/" + String(repeating: "a", count: 2000)) == nil)
    }

    @Test func computesTheCalendarLinkOfAnEvent() {
        let start = Date(timeIntervalSinceReferenceDate: 819_102_615.5)
        let context = DataContext(snapshot: DataSnapshot(points: ["calendar.next.start": DataPoint(.date(start), updatedAt: .now)]))
        #expect(MiniAppLink(string: "=calendarURL(calendar.next.start)").url(in: context)?.absoluteString == "calshow:819102615")
        #expect(MiniAppLink(string: "=calendarURL(calendar.next2.start)").url(in: context) == nil)
        #expect(MiniAppLink(string: "='javascript:' + 'x'").url(in: context) == nil)
    }

    private func todos(id: String?) -> DataContext {
        DataContext(snapshot: DataSnapshot(points: id.map { ["query.todo.1.id": DataPoint(.text($0), updatedAt: .now)] } ?? [:]))
    }

    @Test func linksToAReminderByItsID() {
        let link = MiniAppLink(string: "=reminderURL(item('todo', 1, 'id'))")
        #expect(link.url(in: todos(id: "4F2A-1"))?.absoluteString == "x-apple-reminderkit://REMCDReminder/4F2A-1")
        #expect(link.url(in: todos(id: nil)) == nil)
    }

    @Test func aTapCompletesTheReminderWithAnID() throws {
        let circle = try node(#"{"type": "symbol", "name": "circle", "completeReminder": "=item('todo', 1, 'id')"}"#)
        #expect(circle.tap(in: todos(id: "4F2A-1")) == .completeReminder(id: "4F2A-1", due: nil, completed: false))
        #expect(circle.tap(in: todos(id: nil)) == nil)
        let encoded = try JSONEncoder().encode(circle)
        #expect(try JSONDecoder().decode(MiniAppNode.self, from: encoded).completeReminder == circle.completeReminder)
        let unreadable = try node(#"{"type": "symbol", "name": "circle", "completeReminder": 12}"#)
        #expect(unreadable.completeReminder == nil)
        #expect(unreadable.unreadable == ["completeReminder"])
    }

    @Test func aTapCarriesTheOccurrenceTheWidgetShows() throws {
        let circle = try node(#"{"type": "symbol", "name": "circle", "completeReminder": "=item('todo', 2, 'id')"}"#)
        let today = Date(timeIntervalSinceReferenceDate: 819_100_800), tomorrow = today.addingTimeInterval(86_400)
        let context = DataContext(snapshot: DataSnapshot(points: [
            "query.todo.1.id": .text("A"), "query.todo.1.due": .date(tomorrow),
            "query.todo.2.id": .text("B"), "query.todo.2.due": .date(today), "query.todo.2.completed": .number(1),
        ].mapValues { DataPoint($0, updatedAt: today) }), date: today)
        #expect(circle.tap(in: context) == .completeReminder(id: "B", due: today, completed: true))
        #expect(ReminderData.isShown(due: today, shown: today))
        #expect(!ReminderData.isShown(due: tomorrow, shown: today))
        #expect(!ReminderData.isShown(due: nil, shown: today))
        #expect(ReminderData.isShown(due: nil, shown: nil))
        #expect(ReminderData.isShown(due: today, shown: nil))
    }

    @Test func onlyMediumAndLargerHomeScreenWidgetsRunTapsOnComponents() {
        #expect(MiniAppWidgetFamily.allCases.filter { $0.opensLinks } == [.systemMedium, .systemLarge, .systemExtraLargePortrait])
    }

    @Test func aSmallWidgetNeverCompletesAReminder() throws {
        let layout = try node(#"{"type": "hstack", "children": [{"type": "symbol", "name": "circle", "completeReminder": "=item('todo', 1, 'id')"}]}"#)
        #expect(layout.firstLink(in: todos(id: "4F2A-1")) == nil)
    }

    @Test func aSmallWidgetOpensTheFirstDrawnLink() throws {
        let layout = try node(#"""
        {"type": "vstack", "children": [
          {"type": "text", "text": "hidden", "when": "=false", "link": "https://hidden.example"},
          {"type": "text", "text": "no link"},
          {"type": "text", "text": "shown", "link": "calshow:1"},
          {"type": "text", "text": "later", "link": "https://later.example"}
        ]}
        """#)
        #expect(layout.firstLink(in: DataContext(snapshot: DataSnapshot()))?.absoluteString == "calshow:1")
    }
}
