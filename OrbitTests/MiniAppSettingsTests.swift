import Foundation
import Testing

struct MiniAppSettingsTests {
    let store = MiniAppSettingsStore(url: Fixtures.temporaryDirectory().appending(path: "miniapp-settings.json"))

    @Test func keepsTheCalendarsOfEachApp() throws {
        #expect(store.load("agenda").calendars == nil)
        try store.save(MiniAppSettings(calendarIDs: ["work", "private"]), for: "agenda")
        try store.save(MiniAppSettings(calendarIDs: ["birthdays"]), for: "party")
        #expect(store.load("agenda").calendars == CalendarSelection(["private", "work"]))
        #expect(store.load("party").calendars == CalendarSelection(["birthdays"]))
        #expect(store.load("other").calendars == nil)
        try store.save(MiniAppSettings(), for: "agenda")
        #expect(Set(store.all().keys) == ["party"])
    }

    @Test func anEmptyPickShowsEveryCalendar() throws {
        try store.save(MiniAppSettings(calendarIDs: []), for: "agenda")
        #expect(store.load("agenda").calendars == nil)
    }

    @Test func onlyAppsThatReadTheCalendarHaveTheSetting() throws {
        func app(bindings: [String], queries: String = "{}") throws -> MiniAppManifest {
            var app = try QueryFixtures.manifest(queries: queries)
            app.dataBindings = bindings
            return app
        }
        for key in ["calendar.next.title", "calendar.upcoming1.title", "shift.next.kind"] {
            #expect(try app(bindings: [key]).readsCalendar, "\(key)")
        }
        #expect(try app(bindings: [], queries: #"{"list": {"source": "calendar"}}"#).readsCalendar)
        #expect(try !app(bindings: ["health.steps.today", "reminders.open.count", "contacts.birthdays.count"],
                         queries: #"{"todo": {"source": "reminders"}}"#).readsCalendar)
    }
}
