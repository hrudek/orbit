import Foundation
import Testing

struct CalendarDataTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return calendar
    }()

    func event(_ title: String, _ start: String, _ end: String, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(title: title, start: Fixtures.date(start), end: Fixtures.date(end), isAllDay: allDay,
                      location: title == "Arzt" ? "Praxis" : nil, calendar: "Privat", color: "#FF2D55")
    }

    func values(_ events: [CalendarEvent], at date: String) -> [String: DataValue] {
        CalendarData.points(events, at: Fixtures.date(date), calendar: calendar).mapValues(\.value)
    }

    @Test func nextEventsSkipEndedAndAllDayEvents() {
        let events = [
            event("Frühstück", "2026-12-12T07:00:00Z", "2026-12-12T08:00:00Z"),
            event("Urlaub", "2026-12-11T23:00:00Z", "2026-12-12T23:00:00Z", allDay: true),
            event("Arzt", "2026-12-12T15:00:00Z", "2026-12-12T16:00:00Z"),
            event("Kino", "2026-12-12T19:00:00Z", "2026-12-12T21:00:00Z"),
            event("Sport", "2026-12-13T09:00:00Z", "2026-12-13T10:00:00Z"),
            event("Später", "2026-12-14T09:00:00Z", "2026-12-14T10:00:00Z"),
        ]
        let values = values(events, at: "2026-12-12T13:05:00Z")
        #expect(values["calendar.next.title"] == .text("Arzt"))
        #expect(values["calendar.next.location"] == .text("Praxis"))
        #expect(values["calendar.next.color"] == .text("#FF2D55"))
        #expect(values["calendar.next2.title"] == .text("Kino"))
        #expect(values["calendar.next3.title"] == .text("Sport"))
        #expect(values["calendar.next2.location"] == nil)
        #expect(values["calendar.today.count"] == .number(4))
        #expect(values["calendar.today.remaining"] == .number(3))
        #expect(values["calendar.tomorrow.count"] == .number(1))
        #expect(values["calendar.freeUntil"] == .date(Fixtures.date("2026-12-12T15:00:00Z")))
        #expect(values["calendar.busyUntil"] == nil)
    }

    @Test func eventAcrossMidnightCountsForBothDays() {
        let party = event("Feier", "2026-12-12T22:00:00Z", "2026-12-13T01:00:00Z")
        let before = values([party], at: "2026-12-12T20:00:00Z")
        #expect(before["calendar.today.count"] == .number(1))
        #expect(before["calendar.tomorrow.count"] == .number(1))
        // 00:30 in Berlin: the party is running, it belongs to the new today.
        let after = values([party], at: "2026-12-12T23:30:00Z")
        #expect(after["calendar.next.title"] == .text("Feier"))
        #expect(after["calendar.today.count"] == .number(1))
        #expect(after["calendar.tomorrow.count"] == .number(0))
        #expect(after["calendar.busyUntil"] == .date(Fixtures.date("2026-12-13T01:00:00Z")))
    }

    @Test func busyUntilFollowsBackToBackEvents() {
        let events = [
            event("A", "2026-12-12T09:00:00Z", "2026-12-12T10:00:00Z"),
            event("B", "2026-12-12T10:00:00Z", "2026-12-12T11:00:00Z"),
            event("C", "2026-12-12T12:00:00Z", "2026-12-12T13:00:00Z"),
        ]
        let values = values(events, at: "2026-12-12T09:30:00Z")
        #expect(values["calendar.busyUntil"] == .date(Fixtures.date("2026-12-12T11:00:00Z")))
        #expect(values["calendar.freeUntil"] == nil)
        #expect(values["calendar.next.title"] == .text("A"))
    }

    @Test func valuesExpireAtTheNextChange() {
        let events = [event("Arzt", "2026-12-12T15:00:00Z", "2026-12-12T16:00:00Z")]
        let points = CalendarData.points(events, at: Fixtures.date("2026-12-12T13:00:00Z"), calendar: calendar)
        #expect(points["calendar.next.title"]?.expiresAt == Fixtures.date("2026-12-12T15:00:00Z"))
        let evening = CalendarData.points(events, at: Fixtures.date("2026-12-12T20:00:00Z"), calendar: calendar)
        #expect(evening["calendar.today.count"]?.expiresAt == Fixtures.date("2026-12-12T23:00:00Z"))
        #expect(evening["calendar.next.title"] == nil)
    }
}

struct ReminderDataTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return calendar
    }()
    let now = Fixtures.date("2026-12-12T13:00:00Z")

    @Test func overdueAndTodayCounts() {
        let reminders = [
            ReminderItem(title: "Gestern", due: Fixtures.date("2026-12-10T23:00:00Z"), dueHasTime: false, list: "Privat"),
            ReminderItem(title: "Heute ohne Zeit", due: Fixtures.date("2026-12-11T23:00:00Z"), dueHasTime: false, list: "Privat"),
            ReminderItem(title: "Heute früh", due: Fixtures.date("2026-12-12T08:00:00Z"), dueHasTime: true, list: "Arbeit"),
            ReminderItem(title: "Heute abend", due: Fixtures.date("2026-12-12T18:00:00Z"), dueHasTime: true, list: "Arbeit"),
            ReminderItem(title: "Morgen", due: Fixtures.date("2026-12-13T08:00:00Z"), dueHasTime: true, list: "Arbeit"),
            ReminderItem(title: "Irgendwann", due: nil, dueHasTime: false, list: "Privat"),
        ]
        let points = ReminderData.points(reminders, at: now, calendar: calendar)
        let values = points.mapValues(\.value)
        #expect(values["reminders.open.count"] == .number(6))
        #expect(values["reminders.today.count"] == .number(4))
        // A date without a time is overdue only after its day.
        #expect(values["reminders.overdue.count"] == .number(2))
        #expect(values["reminders.next.title"] == .text("Gestern"))
        #expect(values["reminders.next2.title"] == .text("Heute ohne Zeit"))
        #expect(values["reminders.next3.title"] == .text("Heute früh"))
        #expect(values["reminders.next3.list"] == .text("Arbeit"))
        #expect(points["reminders.overdue.count"]?.expiresAt == Fixtures.date("2026-12-12T18:00:00Z"))
    }

    @Test func noRemindersReadZero() {
        let values = ReminderData.points([], at: now, calendar: calendar).mapValues(\.value)
        #expect(values == [
            "reminders.open.count": .number(0), "reminders.today.count": .number(0), "reminders.overdue.count": .number(0),
        ])
    }
}

struct BirthdayDataTests {
    func upcoming(_ birthdays: [Birthday], at date: String) -> [UpcomingBirthday] {
        BirthdayData.upcoming(birthdays, at: Fixtures.date(date), timeZone: Fixtures.berlin)
    }

    @Test func wrapsAroundTheEndOfTheYear() {
        let birthdays = [
            Birthday(name: "Neujahr", month: 1, day: 2, year: 1990),
            Birthday(name: "Silvester", month: 12, day: 31),
            Birthday(name: "Gestern", month: 12, day: 19, year: 1980),
            Birthday(name: "Februar", month: 2, day: 1),
        ]
        let result = upcoming(birthdays, at: "2026-12-20T10:00:00Z")
        #expect(result.map(\.name) == ["Silvester", "Neujahr"])
        #expect(result.map(\.days) == [11, 13])
        #expect(result[1].age == 37)
        #expect(result[0].age == nil)
    }

    @Test func todayCountsAndUsesTheLocalDay() {
        // 23:30 UTC on 19 December is already 20 December in Berlin.
        let result = upcoming([Birthday(name: "Heute", month: 12, day: 20, year: 2000)], at: "2026-12-19T23:30:00Z")
        #expect(result.first?.days == 0)
        #expect(result.first?.age == 26)
    }

    @Test func leapDayFallsOnTheTwentyEighthInOtherYears() {
        let leapling = [Birthday(name: "Schalttag", month: 2, day: 29, year: 2000)]
        let common = upcoming(leapling, at: "2027-02-20T10:00:00Z")
        #expect(common.first?.date == Fixtures.date("2027-02-27T23:00:00Z"))
        #expect(common.first?.age == 27)
        let leap = upcoming(leapling, at: "2028-02-20T10:00:00Z")
        #expect(leap.first?.date == Fixtures.date("2028-02-28T23:00:00Z"))
        #expect(upcoming([Birthday(name: "Ungültig", month: 4, day: 31)], at: "2027-04-20T10:00:00Z").isEmpty)
    }

    @Test func pointsListTheFirstThree() {
        let birthdays = (1...5).map { Birthday(name: "P\($0)", month: 12, day: 20 + $0) }
        let values = BirthdayData.points(birthdays, at: Fixtures.date("2026-12-20T10:00:00Z"), timeZone: Fixtures.berlin).mapValues(\.value)
        #expect(values["contacts.birthdays.count"] == .number(5))
        #expect(values["contacts.birthdays.next3.name"] == .text("P3"))
        #expect(values["contacts.birthdays.next.days"] == .number(1))
        #expect(values["contacts.birthdays.next.age"] == nil)
    }
}

struct WeatherDataTests {
    static let json = """
    {"latitude":52.52,"longitude":13.42,"utc_offset_seconds":3600,
     "hourly":{"time":[1765530000,1765533600,1765537200],"temperature_2m":[2.4,3.6,null],"weather_code":[61,80,3],"is_day":[1,0,0]},
     "daily":{"time":[1765494000,1765580400],"temperature_2m_max":[4.2,6.0],"temperature_2m_min":[-1.5,0.4],
              "precipitation_probability_max":[85,null],"sunrise":[1765523040,1765609500],"sunset":[1765551600,1765638000]}}
    """

    func report() throws -> WeatherReport {
        try WeatherData.decode(Data(Self.json.utf8), fetchedAt: Date(timeIntervalSince1970: 1_765_530_000))
    }

    @Test func picksTheHourAndDayOfTheDate() throws {
        let points = WeatherData.points(try report(), at: Date(timeIntervalSince1970: 1_765_534_000))
        let values = points.mapValues(\.value)
        #expect(values["weather.temperature"] == .number(3.6))
        #expect(values["weather.code"] == .number(80))
        #expect(values["weather.condition"] == .text("Light showers"))
        #expect(values["weather.symbol"] == .text("cloud.moon.rain.fill"))
        #expect(values["weather.high"] == .number(4.2))
        #expect(values["weather.low"] == .number(-1.5))
        #expect(values["weather.precipitation"] == .number(0.85))
        #expect(values["weather.sunrise"] == .date(Date(timeIntervalSince1970: 1_765_523_040)))
        #expect(points["weather.temperature"]?.expiresAt == Date(timeIntervalSince1970: 1_765_537_200))
        #expect(points["weather.high"]?.expiresAt == Date(timeIntervalSince1970: 1_765_580_400))
    }

    @Test func missingValuesAndDatesOutsideTheReport() throws {
        let report = try report()
        let lastHour = WeatherData.points(report, at: Date(timeIntervalSince1970: 1_765_537_300))
        #expect(lastHour["weather.temperature"] == nil)
        #expect(lastHour["weather.condition"]?.value == .text("Overcast"))
        let later = WeatherData.points(report, at: Date(timeIntervalSince1970: 1_765_700_000))
        #expect(Set(later.keys) == ["weather.updated"])
    }

    @Test func mapsWMOCodes() {
        #expect(WeatherCondition(code: 0).text == "Clear")
        #expect(WeatherCondition(code: 0).symbol(isDay: false) == "moon.stars.fill")
        #expect(WeatherCondition(code: 3).symbol(isDay: false) == "cloud.fill")
        #expect(WeatherCondition(code: 65).symbol(isDay: true) == "cloud.heavyrain.fill")
        #expect(WeatherCondition(code: 99).text == "Thunderstorm with hail")
        #expect(WeatherCondition(code: 42).text == "Unknown")
    }

    @Test func roundsCoordinatesInTheRequest() {
        let url = WeatherData.forecastURL(latitude: 52.520_8, longitude: 13.409_5).absoluteString
        #expect(url.contains("latitude=52.52&longitude=13.41"))
        #expect(url.hasPrefix("https://api.open-meteo.com/v1/forecast?"))
    }

    @Test func staleWhenOldOrFarAway() throws {
        let cache = SystemDataCache(weather: try report())
        let fetched = Date(timeIntervalSince1970: 1_765_530_000)
        #expect(!cache.weatherIsStale(at: fetched.addingTimeInterval(600), latitude: 52.52, longitude: 13.42))
        #expect(cache.weatherIsStale(at: fetched.addingTimeInterval(3600), latitude: 52.52, longitude: 13.42))
        #expect(cache.weatherIsStale(at: fetched.addingTimeInterval(600), latitude: 48.14, longitude: 11.58))
        #expect(SystemDataCache().weatherIsStale(at: fetched, latitude: 0, longitude: 0))
    }
}

struct DeviceDataTests {
    @Test func motionPrefersTheMostSpecificActivity() {
        #expect(MotionActivity(stationary: true, walking: false, running: false, cycling: false, automotive: true) == .automotive)
        #expect(MotionActivity(stationary: false, walking: true, running: true, cycling: false, automotive: false) == .running)
        #expect(MotionActivity(stationary: true, walking: false, running: false, cycling: false, automotive: false).text == "Still")
        #expect(MotionActivity(stationary: false, walking: false, running: false, cycling: false, automotive: false) == .unknown)
        let now = Fixtures.date("2026-12-12T13:00:00Z")
        #expect(MotionActivity.walking.points(at: now)["motion.activity"]?.expiresAt == now.addingTimeInterval(1800))
    }

    @Test func batteryStates() {
        let now = Fixtures.date("2026-12-12T13:00:00Z")
        let charging = BatteryStatus(level: 0.42, state: .charging).points(at: now).mapValues(\.value)
        #expect(charging["device.battery.level"] == .number(0.42))
        #expect(charging["device.battery.charging"] == .number(1))
        #expect(charging["device.battery.state"] == .text("Charging"))
        let unknown = BatteryStatus(level: -1, state: .unknown).points(at: now).mapValues(\.value)
        #expect(unknown["device.battery.level"] == nil)
        #expect(unknown["device.battery.charging"] == .number(0))
    }

    @Test func replacingASourceDropsItsOldKeys() {
        let now = Fixtures.date("2026-12-12T13:00:00Z")
        var snapshot = DataSnapshot(points: [
            "calendar.next2.title": DataPoint(.text("Alt"), updatedAt: now),
            DataKey.stepsToday: DataPoint(.number(5), updatedAt: now),
        ])
        snapshot.replace([.calendar: ["calendar.next.title": DataPoint(.text("Neu"), updatedAt: now, expiresAt: now.addingTimeInterval(60))]])
        #expect(Set(snapshot.points.keys) == ["calendar.next.title", DataKey.stepsToday])
        #expect(snapshot.nextSystemChange(after: now) == now.addingTimeInterval(60))
    }

    @Test func accessStates() {
        #expect(DataAccess.notDetermined.canRequest)
        #expect(DataAccess.writeOnly.canRequest)
        #expect(!DataAccess.denied.canRequest)
        #expect(DataAccess.limited.allowsReading)
        #expect(!DataAccess.writeOnly.allowsReading)
    }
}

struct SystemRegistryTests {
    /// Every key a provider writes is in the registry, under its source and with the kind it holds.
    @Test func providerKeysAreRegistered() throws {
        let now = Date(timeIntervalSince1970: 1_765_534_000)
        let calendar = Calendar(identifier: .gregorian)
        let events = (0..<4).map {
            CalendarEvent(title: "E\($0)", start: now.addingTimeInterval(Double($0) * 3600 - 1800),
                          end: now.addingTimeInterval(Double($0) * 3600 + 1800), location: "Ort", calendar: "Privat", color: "#FFFFFF")
        } + [CalendarEvent(title: "Später", start: now.addingTimeInterval(7200), end: now.addingTimeInterval(9000), calendar: "Privat")]
        let reminders = (0..<4).map { ReminderItem(title: "R\($0)", due: now.addingTimeInterval(Double($0) * 3600), dueHasTime: true, list: "L") }
        let birthdays = (1...4).map { Birthday(name: "B\($0)", month: 12, day: 13 + $0, year: 1990) }
        let sources: [SystemDataKey.Source: [String: DataPoint]] = [
            .calendar: CalendarData.points(events, at: now, calendar: calendar)
                .merging(CalendarData.points(events, at: now.addingTimeInterval(-3600), calendar: calendar)) { new, _ in new },
            .reminders: ReminderData.points(reminders, at: now, calendar: calendar),
            .contacts: BirthdayData.points(birthdays, at: now, timeZone: Fixtures.berlin),
            .location: Place(latitude: 1, longitude: 2, locality: "A", name: "B", updatedAt: now).points,
            .weather: WeatherData.points(try WeatherData.decode(Data(WeatherDataTests.json.utf8), fetchedAt: now), at: now),
            .motion: MotionActivity.walking.points(at: now),
            .battery: BatteryStatus(level: 0.5, state: .charging).points(at: now),
        ]
        var written: Set<String> = []
        for (source, points) in sources {
            for (key, point) in points {
                written.insert(key)
                let binding = try #require(DataCatalog.binding(for: key), "\(key) is not registered")
                #expect(binding.source == .system(source), "\(key)")
                let kind: DataKey.Kind = switch point.value {
                case .number: .number
                case .date: .date
                case .text: .text
                }
                #expect(binding.kind == kind, "\(key)")
            }
        }
        let registered = DataCatalog.sourceKeys.filter { if case .system = $0.source { true } else { false } }.map(\.key)
        #expect(Set(registered) == written)
    }
}
