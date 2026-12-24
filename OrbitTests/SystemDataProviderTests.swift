import Foundation
import Testing

@MainActor
final class FakeReaders: SystemDataReading {
    var access: [Permission: DataAccess] = [:]
    var answers: [Permission: DataAccess] = [:]
    var requested: [Permission] = []
    var events: [CalendarEvent] = []
    var reminders: [ReminderItem] = []
    var completed: [ReminderItem] = []
    var birthdayList: [Birthday] = []
    var location: Place?
    var geocoded = 0

    func access(_ source: Permission) async -> DataAccess { access[source] ?? .notDetermined }
    func request(_ source: Permission) async {
        requested.append(source)
        access[source] = answers[source] ?? .denied
    }
    var intervals: [DateInterval] = []
    var whileReadingEvents: () -> Void = {}
    func events(in interval: DateInterval) async -> [CalendarEvent] {
        intervals.append(interval)
        whileReadingEvents()
        return events
    }
    func openReminders() async -> [ReminderItem] { reminders }
    var completedSince: [Date] = []
    func completedReminders(since start: Date) async -> [ReminderItem] {
        completedSince.append(start)
        return completed
    }
    func birthdays() async -> [Birthday] { birthdayList }
    func currentLocation() async -> Place? { location }
    func geocode(_ place: Place) async -> Place {
        geocoded += 1
        var place = place
        place.locality = "Berlin"
        return place
    }
    func battery() -> BatteryStatus { BatteryStatus(level: 0.5, state: .unplugged) }
    func startMotionUpdates(_ update: @escaping @MainActor (MotionActivity) -> Void) {}
    func stopMotionUpdates() {}
}

final class FakeWeather: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var requests: Int { lock.withLock { count } }

    var client: WeatherClient {
        WeatherClient { [self] _ in
            lock.withLock { count += 1 }
            return Data(WeatherDataTests.json.utf8)
        }
    }
}

@MainActor
struct SystemDataProviderTests {
    let readers = FakeReaders()
    let weather = FakeWeather()
    let store = SystemDataCacheStore(url: Fixtures.temporaryDirectory().appending(path: "system-data.json"))
    var now = Date(timeIntervalSince1970: 1_765_534_000)

    func provider() -> (SystemDataProvider, () -> DataSnapshot) {
        let clock = Clock(now)
        let provider = SystemDataProvider(readers: readers, weather: weather.client, cacheStore: store,
                                          calendar: Calendar(identifier: .gregorian), clock: { clock.now })
        let published = Published()
        provider.publish = { published.snapshot.replace($0) }
        return (provider, { published.snapshot })
    }

    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    final class Published {
        var snapshot = DataSnapshot()
    }

    @Test func computesEachAppsQueriesOverTheirLongestWindow() async throws {
        readers.access = [.calendar: .granted]
        readers.events = [CalendarEvent(title: "Früh", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), calendar: "Lisa")]
        let app = try QueryFixtures.manifest(queries: #"{"shifts": {"source": "calendar", "days": 45}}"#)
        let (provider, snapshot) = provider()
        provider.apps = { [app] }
        await provider.refresh()
        #expect(snapshot().points["query@shift-plan.shifts.1.title"]?.value == .text("Früh"))
        #expect(snapshot().points["query@shift-plan.shifts.count"]?.value == .number(1))
        let window = try #require(readers.intervals.last)
        #expect(window.duration >= 44 * 86_400)
        readers.access = [.calendar: .denied]
        await provider.refresh()
        #expect(snapshot().points.keys.contains { $0.hasPrefix("query@") } == false)
    }

    @Test func anAppReadsOnlyItsCalendarsAndOthersAll() async throws {
        func event(_ title: String, in id: String, after hours: Double) -> CalendarEvent {
            CalendarEvent(title: title, start: now.addingTimeInterval(hours * 3600), end: now.addingTimeInterval(hours * 3600 + 600), calendar: id, calendarID: id)
        }
        readers.access = [.calendar: .granted]
        readers.events = [event("Meeting", in: "work", after: 1), event("Dentist", in: "private", after: 2)]
        func app(_ id: String) throws -> MiniAppManifest {
            var app = try QueryFixtures.manifest(id: id, queries: #"{"list": {"source": "calendar"}}"#)
            app.dataBindings += ["calendar.next.title", "calendar.next2.title", "calendar.upcoming1.title"]
            return app
        }
        let apps = [try app("mine"), try app("other")]
        var selection = CalendarSelection(["private"])
        let (provider, snapshot) = provider()
        provider.apps = { apps }
        provider.calendars = { $0 == "mine" ? selection : nil }
        await provider.refresh()
        let mine = snapshot().forApp("mine").points.mapValues(\.value)
        #expect(mine["calendar.next.title"] == .text("Dentist"))
        #expect(mine["calendar.next2.title"] == nil)
        #expect(mine["calendar.upcoming1.title"] == .text("Dentist"))
        #expect(mine["query.list.count"] == .number(1))
        #expect(snapshot().keepingQueries(of: "mine").points["calendar.next.title"]?.value == .text("Dentist"))
        let other = snapshot().forApp("other").points.mapValues(\.value)
        #expect(other["calendar.next.title"] == .text("Meeting"))
        #expect(other["query.list.count"] == .number(2))
        #expect(!other.keys.contains { $0.hasPrefix("calendar@") })

        let watch = WatchPayload(miniApps: [apps[0]], snapshot: snapshot()).trimmed().payload.snapshot
        #expect(watch.forApp("mine").points["calendar.next.title"]?.value == .text("Dentist"))

        selection = CalendarSelection(["deleted"])
        provider.recompute()
        #expect(snapshot().forApp("mine").points["calendar.next.title"] == nil)
        #expect(snapshot().forApp("mine").points["query.list.count"]?.value == .number(0))

        selection = nil
        provider.recompute()
        #expect(snapshot().forApp("mine").points["calendar.next.title"]?.value == .text("Meeting"))
    }

    @Test func remindersAndBirthdaysQueriesReadCompletedRemindersAndTheBirthdays() async throws {
        readers.access = [.reminders: .granted, .contacts: .granted]
        readers.reminders = [ReminderItem(title: "Milch", due: nil, dueHasTime: false, list: "Einkauf")]
        readers.completed = [ReminderItem(title: "Müll", due: nil, dueHasTime: false, list: "Home", completedAt: now.addingTimeInterval(-3600))]
        readers.birthdayList = [Birthday(name: "Ada", month: 12, day: 13)]
        let app = try QueryFixtures.manifest(id: "home", queries: #"""
        {"todo": {"source": "reminders", "completed": "include"}, "people": {"source": "birthdays"}}
        """#)
        let (provider, snapshot) = provider()
        await provider.refresh()
        #expect(readers.completedSince.isEmpty)
        provider.apps = { [app] }
        await provider.refresh()
        #expect(readers.completedSince.count == 1)
        let points = snapshot().points
        #expect(points["query@home.todo.count"]?.value == .number(2))
        #expect(points["query@home.todo.2.title"]?.value == .text("Müll"))
        #expect(points["query@home.people.1.name"]?.value == .text("Ada"))
        #expect(points["reminders.open.count"]?.value == .number(1))
        readers.access = [:]
        await provider.refresh()
        #expect(snapshot().points.keys.contains { $0.hasPrefix("query@") } == false)
    }

    /// A snapshot from an earlier process, and a fresh provider over it whose calendar and reminders were not read yet.
    func coldLaunch() throws -> (SystemDataProvider, () -> DataSnapshot, DataSnapshot) {
        let stored = DataSnapshot(points: [
            "calendar.next.title": DataPoint(.text("Zahnarzt"), updatedAt: now),
            "calendar.upcoming.count": DataPoint(.number(1), updatedAt: now),
            "shift.count7d": DataPoint(.number(4), updatedAt: now),
            "reminders.open.count": DataPoint(.number(3), updatedAt: now),
            "query@home.shifts.count": DataPoint(.number(2), updatedAt: now),
            "query@home.shifts.1.title": DataPoint(.text("Früh"), updatedAt: now),
            "query@home.todo.count": DataPoint(.number(3), updatedAt: now),
        ])
        let app = try QueryFixtures.manifest(id: "home", queries: #"{"shifts": {"source": "calendar"}, "todo": {"source": "reminders"}}"#)
        let clock = Clock(now)
        let provider = SystemDataProvider(readers: readers, weather: weather.client, cacheStore: store,
                                          calendar: Calendar(identifier: .gregorian), clock: { clock.now })
        let published = Published()
        published.snapshot = stored
        provider.apps = { [app] }
        provider.storedQueries = { published.snapshot.points }
        provider.publish = { published.snapshot.replace($0) }
        readers.access = [.calendar: .granted, .reminders: .granted]
        readers.events = [CalendarEvent(title: "Doctor", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), calendar: "Personal")]
        return (provider, { published.snapshot }, stored)
    }

    static let unreadKeys = ["calendar.next.title", "calendar.upcoming.count", "shift.count7d", "reminders.open.count",
                             "query@home.shifts.count", "query@home.shifts.1.title", "query@home.todo.count"]

    @Test func aRecomputeBeforeTheFirstReadKeepsTheStoredCalendarAndReminders() async throws {
        let (provider, snapshot, stored) = try coldLaunch()
        provider.health = HealthQueryInputs()
        provider.recompute()
        for key in Self.unreadKeys { #expect(snapshot().points[key] == stored.points[key], "\(key)") }
        #expect(snapshot().points["device.battery.level"] != nil)
        await provider.refresh()
        #expect(snapshot().points["calendar.next.title"]?.value == .text("Doctor"))
        #expect(snapshot().points["reminders.open.count"]?.value == .number(0))
        #expect(snapshot().points["query@home.shifts.1.title"]?.value == .text("Doctor"))
        #expect(snapshot().points["query@home.todo.count"]?.value == .number(0))
    }

    @Test func aRecomputeDuringTheFirstCalendarReadKeepsTheStoredValues() async throws {
        let (provider, snapshot, stored) = try coldLaunch()
        var during: [String: DataPoint] = [:]
        readers.whileReadingEvents = {
            provider.recompute()
            during = snapshot().points
        }
        await provider.refresh()
        for key in Self.unreadKeys { #expect(during[key] == stored.points[key], "\(key)") }
        #expect(snapshot().points["calendar.next.title"]?.value == .text("Doctor"))
    }

    @Test func readsOnlyAllowedSources() async {
        readers.access = [.calendar: .granted, .reminders: .denied, .contacts: .limited]
        readers.events = [CalendarEvent(title: "Doctor", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), calendar: "Personal")]
        readers.reminders = [ReminderItem(title: "Secret", due: nil, dueHasTime: false, list: "Personal")]
        readers.birthdayList = [Birthday(name: "Ada", month: 12, day: 13)]
        let (provider, snapshot) = provider()
        await provider.refresh()
        let points = snapshot().points
        #expect(points["calendar.next.title"]?.value == .text("Doctor"))
        #expect(points["reminders.open.count"] == nil)
        #expect(points["contacts.birthdays.count"] != nil)
        #expect(points["device.battery.level"]?.value == .number(0.5))
        #expect(points["weather.updated"] == nil)
    }

    @Test func revokedAccessClearsTheKeys() async {
        readers.access = [.calendar: .granted]
        readers.events = [CalendarEvent(title: "Doctor", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), calendar: "Personal")]
        let (provider, snapshot) = provider()
        await provider.refresh()
        #expect(snapshot().points["calendar.next.title"] != nil)
        readers.access[.calendar] = .denied
        await provider.refresh()
        #expect(!snapshot().points.keys.contains { $0.hasPrefix("calendar.") })
    }

    @Test func weatherAndGeocodingOnlyWhenNeeded() async throws {
        readers.access = [.location: .granted]
        readers.location = Place(latitude: 52.52, longitude: 13.42, locality: nil, name: nil, updatedAt: now)
        let (provider, snapshot) = provider()
        await provider.refresh()
        #expect(weather.requests == 1)
        #expect(readers.geocoded == 1)
        #expect(snapshot().points["location.place"]?.value == .text("Berlin"))
        #expect(snapshot().points["weather.condition"] != nil)
        readers.location = Place(latitude: 52.5201, longitude: 13.4201, locality: nil, name: nil, updatedAt: now)
        await provider.refresh()
        #expect(weather.requests == 1)
        #expect(readers.geocoded == 1)
        #expect(store.load().weather != nil)
    }

    @Test func allowAllAsksOnlyWhatIOSStillAsks() async {
        readers.access = [.health: .requested, .calendar: .denied, .reminders: .notDetermined, .location: .notDetermined,
                          .contacts: .notDetermined, .motion: .unavailable]
        readers.answers = [.reminders: .granted, .location: .granted, .contacts: .limited]
        let permissions = DataPermissions(readers: readers)
        await permissions.requestAll()
        #expect(readers.requested == [.reminders, .location, .contacts])
        #expect(permissions.access[.location] == .granted)
        #expect(permissions.readable == [.health, .reminders, .location, .contacts])
        #expect(!permissions.isRequesting)
    }

    @Test func demoModeShowsEverySourceAllowed() async {
        let permissions = DataPermissions(readers: DemoSystemDataReaders())
        await permissions.refresh()
        #expect(permissions.readable == Permission.allCases)
        #expect(permissions.requestable.isEmpty)
    }

    @Test func aCompletedRowStaysForTheUndoWindowAndLeavesOnTime() async throws {
        let completions = ReminderCompletionStore(url: Fixtures.temporaryDirectory().appending(path: "completions.json"))
        let provider = SystemDataProvider(readers: readers, weather: weather.client, cacheStore: store, completionStore: completions,
                                          calendar: Calendar(identifier: .gregorian), clock: { now })
        let published = Published()
        provider.publish = { published.snapshot.replace($0) }
        let app = try QueryFixtures.manifest(id: "home", queries: #"{"todo":{"source":"reminders"}}"#)
        provider.apps = { [app] }
        readers.access = [.reminders: .granted]
        let reminder = ReminderItem(title: "Demo", due: nil, dueHasTime: false, list: "List", id: "test")
        let shown = now.addingTimeInterval(0.2 - ReminderCompletion.visibleTime - ReminderCompletion.renderTime)
        try completions.add(ReminderCompletion(item: reminder, completedAt: shown, shownAt: shown))
        await provider.refreshReminders()
        #expect(published.snapshot.points["query@home.todo.1.id"]?.value == .text("test"))
        #expect(published.snapshot.points["query@home.todo.1.completed"]?.value == .number(1))
        for _ in 0..<400 where published.snapshot.points["query@home.todo.1.id"] != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(published.snapshot.points["query@home.todo.1.id"] == nil)
    }
}
