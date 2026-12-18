import Foundation
import Testing

struct CalendarSelectionTests {
    let calendar = QueryFixtures.calendar
    let now = Fixtures.date("2026-12-12T10:00:00Z")

    func event(_ title: String, _ start: String, _ end: String, in calendarID: String?) -> CalendarEvent {
        var event = QueryFixtures.event(title, start, end)
        event.calendarID = calendarID
        return event
    }

    var events: [CalendarEvent] {
        [
            event("Meeting", "2026-12-12T13:00:00Z", "2026-12-12T14:00:00Z", in: "work"),
            event("Früh", "2026-12-13T05:00:00Z", "2026-12-13T13:00:00Z", in: "work"),
            event("Christmas", "2026-12-24T23:00:00Z", "2026-12-25T23:00:00Z", in: "google-holidays"),
            event("Christmas", "2026-12-24T23:00:00Z", "2026-12-25T23:00:00Z", in: "icloud-holidays"),
            event("Dentist", "2026-12-12T15:00:00Z", "2026-12-12T16:00:00Z", in: "private"),
            event("Unknown", "2026-12-12T17:00:00Z", "2026-12-12T18:00:00Z", in: nil),
        ]
    }

    @Test func noPickKeepsEveryCalendar() {
        #expect(CalendarSelection(nil) == nil)
        #expect(CalendarSelection([]) == nil)
    }

    @Test func aPickKeepsOnlyEventsOfItsCalendars() throws {
        let selection = try #require(CalendarSelection(["work", "icloud-holidays"]))
        #expect(selection.events(events).map(\.title) == ["Meeting", "Früh", "Christmas"])
        #expect(selection.events(events).map(\.calendarID) == ["work", "work", "icloud-holidays"])
    }

    @Test func aPickOfOnlyRemovedCalendarsShowsNoEvents() throws {
        #expect(try #require(CalendarSelection(["deleted"])).events(events).isEmpty)
    }

    @Test func calendarUpcomingShiftAndQueryValuesComeFromThePickedCalendars() throws {
        let picked = try #require(CalendarSelection(["private"])).events(events)
        let today = CalendarData.points(picked, at: now, calendar: calendar).mapValues(\.value)
        #expect(today["calendar.next.title"] == .text("Dentist"))
        #expect(today["calendar.today.count"] == .number(1))
        #expect(UpcomingData.points(picked, at: now, calendar: calendar).values.allSatisfy { $0.value != .text("Meeting") })
        #expect(ShiftData.points(picked, at: now, calendar: calendar)["shift.next.kind"] == nil)
        #expect(ShiftData.points(events, at: now, calendar: calendar)["shift.next.kind"]?.value == .text("Früh"))

        let manifest = try QueryFixtures.manifest(queries: #"{"shifts": {"source": "calendar", "days": 30}}"#)
        let points = MiniAppQueries.points(for: manifest, inputs: QueryInputs(events: picked), at: now, calendar: calendar)
        #expect(points.first { $0.key.hasSuffix(".shifts.count") }?.value.value == .number(1))
    }

    @Test func calendarsOfTheSameNameShowTheirAccount() {
        let titles = CalendarChoice.titles(of: [
            CalendarChoice(id: "google-holidays", name: "Holidays", source: "me@gmail.com"),
            CalendarChoice(id: "icloud-holidays", name: "Holidays", source: "iCloud"),
            CalendarChoice(id: "work", name: "Work", source: "iCloud"),
        ])
        #expect(titles == ["google-holidays": "Holidays (me@gmail.com)", "icloud-holidays": "Holidays (iCloud)", "work": "Work"])
    }
}
