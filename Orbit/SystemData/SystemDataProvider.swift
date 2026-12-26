import Foundation
#if canImport(os)
import os
#endif

@MainActor
protocol SystemDataReading: AnyObject {
    func access(_ source: Permission) async -> DataAccess
    func request(_ source: Permission) async
    func events(in interval: DateInterval) async -> [CalendarEvent]
    func openReminders() async -> [ReminderItem]
    func completedReminders(since start: Date) async -> [ReminderItem]
    func birthdays() async -> [Birthday]
    func currentLocation() async -> Place?
    func geocode(_ place: Place) async -> Place
    func battery() -> BatteryStatus
    func startMotionUpdates(_ update: @escaping @MainActor (MotionActivity) -> Void)
    func stopMotionUpdates()
}

@MainActor
final class SystemDataProvider {
    var publish: ([SystemDataKey.Source: [String: DataPoint]]) -> Void = { _ in }
    /// The apps whose queries to compute.
    var apps: () -> [MiniAppManifest] = { [] }
    /// The calendars an app shows, nil for all of them.
    var calendars: (String) -> CalendarSelection? = { _ in nil }
    /// The query values the snapshot holds, which queries keep while their input cannot be or was not yet read.
    var storedQueries: () -> [String: DataPoint] = { [:] }
    /// What HealthKit last gave for Health queries; the Health reader sets it, then recomputes.
    var health: HealthQueryInputs?
    /// Fetches the apps' executor queries; nil without Executor (tests, demo).
    var executorQueries: ExecutorQueryFetcher?
    /// After executor query results changed and were published.
    var queriesFetched: () -> Void = {}
    /// Keeps the app running in the background until the returned closure is called.
    var holdBackgroundTime: () -> @MainActor () -> Void = { {} }

    let readers: any SystemDataReading
    private let weather: WeatherClient
    private let cacheStore: SystemDataCacheStore
    private let calendar: Calendar
    private let clock: () -> Date
    private var cache: SystemDataCache
    private var events: [CalendarEvent]?
    private var reminders: [ReminderItem]?
    private var completedReminders: [ReminderItem]?
    private var published: [SystemDataKey.Source: [String: DataPoint]] = [:]
    private var ticker: Task<Void, Never>?
    private var lastRefresh: Date?
    private var tapFetches: [String: Task<Void, Never>] = [:]
    /// The inputs read in this process; until then, such as in a background launch, their stored values stay.
    private var read: Set<Permission> = []

    static let placeDistance: Double = 500
    static let placeLifetime: TimeInterval = 60 * 60
    static let refreshInterval: TimeInterval = 5 * 60
    /// How long a tapped widget's queries may take.
    static let tapFetchTimeout: Duration = .seconds(8)
    /// How long a tap waits for its fetch. The widget may not redraw before the tap's intent returns, so a slower fetch
    /// goes on in the background and reloads the widgets once it is done.
    static let tapWait: Duration = .seconds(3)

    init(readers: any SystemDataReading, weather: WeatherClient = WeatherClient(), cacheStore: SystemDataCacheStore = .shared,
         calendar: Calendar = .autoupdatingCurrent, clock: @escaping () -> Date = { .now }) {
        self.readers = readers
        self.weather = weather
        self.cacheStore = cacheStore
        self.calendar = calendar
        self.clock = clock
        cache = cacheStore.load()
    }

    func refresh() async {
        let now = clock()
        lastRefresh = now
        events = await readers.access(.calendar).allowsReading
            ? await readers.events(in: Self.eventWindow(apps(), at: now, calendar: calendar)) : nil
        read.insert(.calendar)
        let open = await readers.access(.reminders).allowsReading ? await readers.openReminders() : nil
        let completedSince = ReminderQuery.completedSince(for: apps().flatMap { $0.parsedQueries(ReminderQuery.self) }, at: now, calendar: calendar)
        var completed: [ReminderItem]?
        if open != nil, let completedSince { completed = await readers.completedReminders(since: completedSince) }
        reminders = open
        completedReminders = completed
        read.insert(.reminders)
        cache.birthdays = await readers.access(.contacts).allowsReading ? await readers.birthdays() : nil
        if await readers.access(.location).allowsReading {
            if let here = await readers.currentLocation() {
                await update(place: here, at: now)
            }
        } else {
            cache.place = nil
            cache.weather = nil
        }
        do {
            try cacheStore.save(cache)
        } catch {
            log("Saving the system data cache failed: \(error.localizedDescription)")
        }
        recompute()
        if executorQueries != nil { Task { await refreshExecutorQueries() } }
    }

    /// Fetches the executor queries that are due and publishes what changed.
    func refreshExecutorQueries() async {
        guard let executorQueries, await executorQueries.fetch(apps()) else { return }
        recompute()
        queriesFetched()
    }

    func widgetTapped(_ app: MiniAppManifest, wait: Duration = tapWait) async {
        guard let fetch = tapFetch(of: app) else { return }
        let end = holdBackgroundTime()
        Task {
            await fetch.value
            end()
        }
        await fetch.wait(atMost: wait)
    }

    /// Fetches the executor queries of the app whose widget was tapped, due or not, and publishes what changed. A tap
    /// during that fetch gets the same task; nil when there is nothing to fetch.
    func tapFetch(of app: MiniAppManifest, timeout: Duration = tapFetchTimeout) -> Task<Void, Never>? {
        guard let executorQueries, !app.parsedQueries(ExecutorQuery.self).isEmpty else { return nil }
        if let running = tapFetches[app.id] { return running }
        let task = Task {
            let changed = await executorQueries.fetchNow(app, timeout: timeout)
            tapFetches[app.id] = nil
            guard changed else { return }
            recompute()
            queriesFetched()
        }
        tapFetches[app.id] = task
        return task
    }

    private func update(place here: Place, at now: Date) async {
        let moved = cache.place.map {
            $0.distance(toLatitude: here.latitude, longitude: here.longitude) >= Self.placeDistance
                || now.timeIntervalSince($0.updatedAt) >= Self.placeLifetime
        } ?? true
        if moved {
            cache.place = await readers.geocode(here)
        }
        guard cache.weatherIsStale(at: now, latitude: here.latitude, longitude: here.longitude) else { return }
        do {
            cache.weather = try await weather.report(latitude: here.latitude, longitude: here.longitude, at: now)
        } catch {
            log("Fetching the weather failed: \(error.localizedDescription)")
        }
    }

    func recompute() {
        let now = clock()
        var sources = cache.points(at: now, timeZone: calendar.timeZone)
        for source in [SystemDataKey.Source.contacts, .location, .weather] where sources[source] == nil {
            sources[source] = [:]
        }
        let window = CalendarData.window(at: now, calendar: calendar)
        if read.contains(.calendar) {
            sources[.calendar] = events.map {
                CalendarData.points($0.filter { $0.overlaps(window.start, window.end) }, at: now, calendar: calendar)
            } ?? [:]
            sources[.upcoming] = events.map { UpcomingData.points($0, at: now, calendar: calendar) } ?? [:]
            sources[.shifts] = events.map { ShiftData.points($0, at: now, calendar: calendar) } ?? [:]
            sources[.appCalendars] = appCalendarPoints(at: now)
        }
        if read.contains(.reminders) {
            sources[.reminders] = reminders.map { ReminderData.points($0, at: now, calendar: calendar) } ?? [:]
        }
        sources[.battery] = readers.battery().points(at: now)
        let inputs = QueryInputs(events: events, health: health, reminders: reminders.map { $0 + (completedReminders ?? []) },
                                 birthdays: cache.birthdays, executor: executorQueries?.results)
        let unread = Set<Permission>([.calendar, .reminders]).subtracting(read)
        sources[.queries] = MiniAppQueries.points(for: apps(), inputs: inputs, at: now, calendar: calendar, earlier: storedQueries(),
                                                  keeping: unread.union([.health]), calendars: calendars)
        let changed = sources.filter { source, points in !Self.sameValues(published[source], points) }
        guard !changed.isEmpty else { return }
        published.merge(changed) { _, new in new }
        publish(changed)
    }

    private func appCalendarPoints(at now: Date) -> [String: DataPoint] {
        guard let events else { return [:] }
        return apps().filter(\.readsCalendar).reduce(into: [:]) { points, app in
            guard let selection = calendars(app.id) else { return }
            points.merge(AppCalendarData.points(for: app, events: events, selection: selection, at: now, calendar: calendar)) { _, new in new }
        }
    }

    /// The 14 days of the shift and upcoming keys, longer when a calendar query asks for more.
    static func eventWindow(_ apps: [MiniAppManifest], at now: Date, calendar: Calendar) -> DateInterval {
        let shifts = ShiftData.window(at: now, calendar: calendar)
        guard let queries = CalendarQuery.window(for: apps.flatMap { $0.parsedQueries(CalendarQuery.self) }, at: now, calendar: calendar),
              queries.end > shifts.end else { return shifts }
        return queries
    }

    func startLiveUpdates() {
        readers.startMotionUpdates { [weak self] activity in
            guard let self else { return }
            publish([.motion: activity.points(at: clock())])
        }
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await self?.tick()
            }
        }
    }

    private func tick() async {
        if let lastRefresh, clock().timeIntervalSince(lastRefresh) < Self.refreshInterval {
            recompute()
        } else {
            await refresh()
        }
    }

    func stopLiveUpdates() {
        readers.stopMotionUpdates()
        ticker?.cancel()
        ticker = nil
    }

    private static func sameValues(_ old: [String: DataPoint]?, _ new: [String: DataPoint]) -> Bool {
        guard let old, old.count == new.count else { return false }
        return new.allSatisfy { key, point in
            old[key].map { $0.value == point.value && $0.expiresAt == point.expiresAt } ?? false
        }
    }

    private func log(_ message: String) {
        #if canImport(os)
        Logger.orbit.error("\(message, privacy: .public)")
        #endif
    }
}

extension Task where Success == Void, Failure == Never {
    /// Waits for the task, but not longer than `limit`; the task goes on after that.
    func wait(atMost limit: Duration) async {
        let (ended, end) = AsyncStream<Void>.makeStream()
        let timer = Task { try? await Task<Never, Never>.sleep(for: limit); end.finish() }
        Task { await value; end.finish() }
        for await _ in ended {}
        timer.cancel()
    }
}
