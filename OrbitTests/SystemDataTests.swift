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
                      location: title == "Doctor" ? "Practice" : nil, calendar: "Personal", color: "#FF2D55")
    }

    func values(_ events: [CalendarEvent], at date: String) -> [String: DataValue] {
        CalendarData.points(events, at: Fixtures.date(date), calendar: calendar).mapValues(\.value)
    }

    @Test func nextEventsSkipEndedAndAllDayEvents() {
        let events = [
            event("Breakfast", "2026-12-12T07:00:00Z", "2026-12-12T08:00:00Z"),
            event("Vacation", "2026-12-11T23:00:00Z", "2026-12-12T23:00:00Z", allDay: true),
            event("Doctor", "2026-12-12T15:00:00Z", "2026-12-12T16:00:00Z"),
            event("Cinema", "2026-12-12T19:00:00Z", "2026-12-12T21:00:00Z"),
            event("Sport", "2026-12-13T09:00:00Z", "2026-12-13T10:00:00Z"),
            event("Later", "2026-12-14T09:00:00Z", "2026-12-14T10:00:00Z"),
        ]
        let values = values(events, at: "2026-12-12T13:05:00Z")
        #expect(values["calendar.next.title"] == .text("Doctor"))
        #expect(values["calendar.next.location"] == .text("Practice"))
        #expect(values["calendar.next.color"] == .text("#FF2D55"))
        #expect(values["calendar.next2.title"] == .text("Cinema"))
        #expect(values["calendar.next3.title"] == .text("Sport"))
        #expect(values["calendar.next2.location"] == nil)
        #expect(values["calendar.today.count"] == .number(4))
        #expect(values["calendar.today.remaining"] == .number(3))
        #expect(values["calendar.tomorrow.count"] == .number(1))
        #expect(values["calendar.freeUntil"] == .date(Fixtures.date("2026-12-12T15:00:00Z")))
        #expect(values["calendar.busyUntil"] == nil)
    }

    @Test func eventAcrossMidnightCountsForBothDays() {
        let party = event("Party", "2026-12-12T22:00:00Z", "2026-12-13T01:00:00Z")
        let before = values([party], at: "2026-12-12T20:00:00Z")
        #expect(before["calendar.today.count"] == .number(1))
        #expect(before["calendar.tomorrow.count"] == .number(1))
        let after = values([party], at: "2026-12-12T23:30:00Z")
        #expect(after["calendar.next.title"] == .text("Party"))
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
        let events = [event("Doctor", "2026-12-12T15:00:00Z", "2026-12-12T16:00:00Z")]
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
            ReminderItem(title: "Yesterday", due: Fixtures.date("2026-12-10T23:00:00Z"), dueHasTime: false, list: "Personal"),
            ReminderItem(title: "Today without time", due: Fixtures.date("2026-12-11T23:00:00Z"), dueHasTime: false, list: "Personal"),
            ReminderItem(title: "Early today", due: Fixtures.date("2026-12-12T08:00:00Z"), dueHasTime: true, list: "Work"),
            ReminderItem(title: "Tonight", due: Fixtures.date("2026-12-12T18:00:00Z"), dueHasTime: true, list: "Work"),
            ReminderItem(title: "Tomorrow", due: Fixtures.date("2026-12-13T08:00:00Z"), dueHasTime: true, list: "Work"),
            ReminderItem(title: "Someday", due: nil, dueHasTime: false, list: "Personal"),
        ]
        let points = ReminderData.points(reminders, at: now, calendar: calendar)
        let values = points.mapValues(\.value)
        #expect(values["reminders.open.count"] == .number(6))
        #expect(values["reminders.today.count"] == .number(4))
        #expect(values["reminders.overdue.count"] == .number(2))
        #expect(values["reminders.next.title"] == .text("Yesterday"))
        #expect(values["reminders.next2.title"] == .text("Today without time"))
        #expect(values["reminders.next3.title"] == .text("Early today"))
        #expect(values["reminders.next3.list"] == .text("Work"))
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
            Birthday(name: "New Year", month: 1, day: 2, year: 1990),
            Birthday(name: "New Year's Eve", month: 12, day: 31),
            Birthday(name: "Yesterday", month: 12, day: 19, year: 1980),
            Birthday(name: "February", month: 2, day: 1),
        ]
        let result = upcoming(birthdays, at: "2026-12-20T10:00:00Z")
        #expect(result.map(\.name) == ["New Year's Eve", "New Year"])
        #expect(result.map(\.days) == [11, 13])
        #expect(result[1].age == 37)
        #expect(result[0].age == nil)
    }

    @Test func todayCountsAndUsesTheLocalDay() {
        let result = upcoming([Birthday(name: "Today", month: 12, day: 20, year: 2000)], at: "2026-12-19T23:30:00Z")
        #expect(result.first?.days == 0)
        #expect(result.first?.age == 26)
    }

    @Test func leapDayFallsOnTheTwentyEighthInOtherYears() {
        let leapling = [Birthday(name: "Leap day", month: 2, day: 29, year: 2000)]
        let common = upcoming(leapling, at: "2027-02-20T10:00:00Z")
        #expect(common.first?.date == Fixtures.date("2027-02-27T23:00:00Z"))
        #expect(common.first?.age == 27)
        let leap = upcoming(leapling, at: "2028-02-20T10:00:00Z")
        #expect(leap.first?.date == Fixtures.date("2028-02-28T23:00:00Z"))
        #expect(upcoming([Birthday(name: "Invalid", month: 4, day: 31)], at: "2027-04-20T10:00:00Z").isEmpty)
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
        let points = WeatherData.points(try report(), at: Date(timeIntervalSince1970: 1_765_534_000), locale: Locale(identifier: "en_US"))
        let values = points.mapValues(\.value)
        #expect(values["weather.temperature"] == .number(3.6))
        #expect(values["weather.code"] == .number(80))
        #expect(values["weather.condition"] == .text("Showers"))
        #expect(values["weather.symbol"] == .text("cloud.rain.fill"))
        #expect(values["weather.high"] == .number(4.2))
        #expect(values["weather.low"] == .number(-1.5))
        #expect(values["weather.precipitation"] == .number(0.85))
        #expect(values["weather.sunrise"] == .date(Date(timeIntervalSince1970: 1_765_523_040)))
        #expect(points["weather.temperature"]?.expiresAt == Date(timeIntervalSince1970: 1_765_537_200))
        #expect(points["weather.high"]?.expiresAt == Date(timeIntervalSince1970: 1_765_580_400))
    }

    @Test func dailyExtremesFollowLocalMidnightOnAPhoneInAnotherZone() async throws {
        let json = """
        {"latitude":50.12,"longitude":10.34,"timezone":"Europe/Berlin","utc_offset_seconds":3600,
         "hourly":{"time":[1770303600],"temperature_2m":[10],"weather_code":[1],"is_day":[1]},
         "daily":{"time":[1770246000,1770332400],"temperature_2m_max":[11,9],"temperature_2m_min":[7,6],
                  "precipitation_probability_max":[20,35],"sunrise":[1770276000,1770362400],"sunset":[1770305100,1770391500]}}
        """
        let now = Fixtures.date("2026-02-05T16:10:00+01:00")
        let midnight = Fixtures.date("2026-02-06T00:00:00+01:00")
        let client = WeatherClient { _ in Data(json.utf8) }
        let report = try await client.report(latitude: 50.12, longitude: 10.34, at: now)
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let today = WeatherData.points(report, at: now, timeZone: zone)
        #expect(today["weather.high"]?.value == .number(11))
        #expect(today["weather.low"]?.value == .number(7))
        #expect(today["weather.low"]?.expiresAt == midnight)
        let tomorrow = WeatherData.points(report, at: midnight, timeZone: zone)
        #expect(tomorrow["weather.high"]?.value == .number(9))
        #expect(tomorrow["weather.low"]?.value == .number(6))
    }

    @Test func dailyForecastUsesLocalMidnightWhenTheOffsetChanges() throws {
        let json = """
        {"latitude":50.12,"longitude":10.34,"timezone":"Europe/Berlin","utc_offset_seconds":3600,
         "hourly":{"time":[],"temperature_2m":[],"weather_code":[],"is_day":[]},
         "daily":{"time":[1774738800,1774825200],"temperature_2m_max":[11,9],"temperature_2m_min":[7,6],
                  "precipitation_probability_max":[20,35],"sunrise":[null,null],"sunset":[null,null]}}
        """
        let now = Fixtures.date("2026-03-29T00:00:00+01:00")
        let midnight = Fixtures.date("2026-03-30T00:00:00+02:00")
        var report = try WeatherData.decode(Data(json.utf8), fetchedAt: now)
        let before = WeatherData.points(report, at: midnight.addingTimeInterval(-1))
        #expect(before["weather.low"]?.value == .number(7))
        #expect(before["weather.high"]?.expiresAt == midnight)
        let after = WeatherData.points(report, at: midnight)
        #expect(after["weather.high"]?.value == .number(9))
        #expect(after["weather.low"]?.value == .number(6))
        report.days.removeLast()
        #expect(WeatherData.points(report, at: midnight)["weather.low"] == nil)
    }

    @Test func missingValuesAndDatesOutsideTheReport() throws {
        let report = try report()
        let lastHour = WeatherData.points(report, at: Date(timeIntervalSince1970: 1_765_537_300), locale: Locale(identifier: "en_US"))
        #expect(lastHour["weather.temperature"] == nil)
        #expect(lastHour["weather.condition"]?.value == .text("Cloudy"))
        let later = WeatherData.points(report, at: Date(timeIntervalSince1970: 1_765_700_000))
        #expect(Set(later.keys) == ["weather.updated"])
    }

    @Test func mapsWMOCodes() {
        let cases: [(ClosedRange<Int>, Bool, String, String, String, String)] = [
            (0...0, true, "Sunny", "Sonnig", "sun.max.fill", "clear-day"),
            (0...0, false, "Clear", "Klar", "moon.stars.fill", "clear-night"),
            (1...1, true, "Mostly sunny", "Meist sonnig", "cloud.sun.fill", "partly-day"),
            (1...1, false, "Mostly clear", "Meist klar", "cloud.moon.fill", "partly-night"),
            (2...2, true, "Partly cloudy", "Teils bewölkt", "cloud.sun.fill", "partly-day"),
            (2...2, false, "Partly cloudy", "Teils bewölkt", "cloud.moon.fill", "partly-night"),
            (3...3, false, "Cloudy", "Bewölkt", "cloud.fill", "cloud"),
            (45...48, true, "Fog", "Nebel", "cloud.fog.fill", "fog"),
            (51...57, true, "Drizzle", "Nieselregen", "cloud.drizzle.fill", "drizzle"),
            (61...67, true, "Rain", "Regen", "cloud.rain.fill", "rain"),
            (71...77, true, "Snow", "Schnee", "cloud.snow.fill", "snow"),
            (80...82, true, "Showers", "Schauer", "cloud.rain.fill", "rain"),
            (85...86, true, "Snow showers", "Schneeschauer", "cloud.snow.fill", "snow"),
            (95...100, true, "Thunderstorm", "Gewitter", "cloud.bolt.fill", "storm"),
            (42...42, true, "Unknown", "Unbekannt", "cloud.fill", "cloud"),
        ]
        var report = Self.hourlyReport()
        for (codes, isDay, english, german, symbol, icon) in cases {
            for code in codes {
                report.hours[0].code = code
                report.hours[0].isDay = isDay
                for (locale, text) in [("de_AT", german), ("en_US", english), ("fr_FR", english)] {
                    let points = WeatherData.points(report, at: report.fetchedAt, locale: Locale(identifier: locale))
                    for key in ["weather", "weather.hour1"] {
                        #expect(points["\(key).condition"]?.value == .text(text), "WMO \(code)")
                        #expect(points["\(key).symbol"]?.value == .text(symbol), "WMO \(code)")
                        #expect(points["\(key).icon"]?.value == .text("weather.\(icon)"), "WMO \(code)")
                    }
                }
            }
        }
    }

    @Test func roundsCoordinatesInTheRequest() {
        let url = WeatherData.forecastURL(latitude: 52.520_8, longitude: 13.409_5).absoluteString
        #expect(url.contains("latitude=52.52&longitude=13.41"))
        #expect(url.contains("timezone=auto"))
        #expect(url.contains("temperature_2m_max,temperature_2m_min"))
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

    /// 48 hours from midnight, Berlin, 2026-12-16: hour i is i °C and i % rain, day from 8:00 to 16:00,
    /// sunrise 8:10 and sunset 16:26.
    static func hourlyReport() -> WeatherReport {
        let midnight = Fixtures.date("2026-12-15T23:00:00Z")
        let hours = (0..<48).map { index in
            WeatherReport.Hour(start: midnight.addingTimeInterval(Double(index) * 3600), temperature: Double(index), code: 0,
                               isDay: (8..<16).contains(index % 24), precipitation: Double(index))
        }
        let days = (0..<2).map { index in
            let start = midnight.addingTimeInterval(Double(index) * 86_400)
            return WeatherReport.Day(start: start, high: 9, low: 2, precipitation: 40,
                                     sunrise: start.addingTimeInterval(8 * 3600 + 600), sunset: start.addingTimeInterval(16 * 3600 + 1560))
        }
        return WeatherReport(latitude: 52.52, longitude: 13.42, fetchedAt: midnight, hours: hours, days: days)
    }

    static func columns(at local: String, in report: WeatherReport = hourlyReport(), locale: Locale = Fixtures.german) -> [String: DataPoint] {
        WeatherData.points(report, at: Fixtures.date(local), timeZone: Fixtures.berlin, locale: locale)
            .filter { $0.key.hasPrefix("weather.hour") }
    }

    static func texts(_ points: [String: DataPoint], _ field: String) -> [String] {
        (1...6).map { index in
            if case .text(let text)? = points["weather.hour\(index).\(field)"]?.value { text } else { "–" }
        }
    }

    @MainActor @Test func demoWeatherShowsSixAfternoonHours() {
        let now = Fixtures.date("2027-01-03T08:00:00Z")
        var snapshot = DataSnapshot()
        snapshot.replace(DemoSystemDataReaders.weather(at: now, locale: Fixtures.german))
        let context = DataContext(snapshot: snapshot, date: now, locale: Fixtures.german)
        #expect(context.value(for: "location.place") == .text("Elmsted"))
        #expect(context.value(for: "weather.condition") == .text("Meist sonnig"))
        #expect(context.value(for: "weather.code") == .number(1))
        #expect(context.value(for: "weather.temperature") == .number(10))
        #expect(context.value(for: "weather.icon") == .text("weather.partly-day"))
        #expect(context.format(key: "weather.high", as: .number) == "11")
        #expect(context.format(key: "weather.low", as: .number) == "7")
        #expect(Self.texts(snapshot.points, "time") == ["16 Uhr", "17 Uhr", "18 Uhr", "19 Uhr", "20 Uhr", "21 Uhr"])
        #expect(Self.texts(snapshot.points, "icon") == ["weather.partly-day", "weather.cloud", "weather.cloud",
                                                        "weather.partly-night", "weather.cloud", "weather.cloud"])
        let temperatures = (1...6).map { context.format(key: "weather.hour\($0).temperature", as: .number) }
        #expect(temperatures == ["10", "9", "8", "7", "7", "7"])
    }

    @Test func hourlyColumnsInsertTheSunset() {
        let points = Self.columns(at: "2026-12-16T14:30:00+01:00")
        #expect(Self.texts(points, "time") == ["14 Uhr", "15 Uhr", "16 Uhr", "16:26", "17 Uhr", "18 Uhr"])
        #expect(Self.texts(points, "symbol") == ["sun.max.fill", "sun.max.fill", "moon.stars.fill", "sunset.fill", "moon.stars.fill", "moon.stars.fill"])
        #expect(Self.texts(points, "condition")[1...3] == ["Sonnig", "Klar", "Sonnenuntergang"])
        #expect(points["weather.hour4.icon"]?.value == .text("weather.sunset"))
        #expect(points["weather.hour4.temperature"]?.value == .number(16))
        #expect(points["weather.hour6.temperature"]?.value == .number(18))
        #expect(points["weather.hour1.precipitation"]?.value == .number(0.14))
        #expect(Set(points.values.map(\.expiresAt)) == [Fixtures.date("2026-12-16T15:00:00+01:00")])
        #expect(points.count == 36)
    }

    @Test func hourlyColumnsRollOverMidnight() {
        let points = Self.columns(at: "2026-12-16T22:30:00+01:00")
        #expect(Self.texts(points, "time") == ["22 Uhr", "23 Uhr", "0 Uhr", "1 Uhr", "2 Uhr", "3 Uhr"])
        #expect(points["weather.hour3.temperature"]?.value == .number(24))
        let english = Self.columns(at: "2026-12-16T22:30:00+01:00", locale: Locale(identifier: "en_US"))
        #expect(Self.texts(english, "time")[0...2] == ["10\u{202F}PM", "11\u{202F}PM", "12\u{202F}AM"])
        let french = Self.columns(at: "2026-12-16T22:30:00+01:00", locale: Locale(identifier: "fr_FR"))
        #expect(Self.texts(french, "time")[0...2] == ["22", "23", "0"])
    }

    @Test func aSunEventInTheCurrentHourComesSecondAndEndsTheEntry() {
        let points = Self.columns(at: "2026-12-16T16:10:00+01:00", locale: Locale(identifier: "en_US"))
        #expect(Self.texts(points, "time") == ["4 PM", "4:26 PM", "5 PM", "6 PM", "7 PM", "8 PM"].map { $0.replacingOccurrences(of: " ", with: "\u{202F}") })
        #expect(points["weather.hour2.condition"]?.value == .text("Sunset"))
        #expect(Set(points.values.map(\.expiresAt)) == [Fixtures.date("2026-12-16T16:26:00+01:00")])
        let after = Self.columns(at: "2026-12-16T16:26:00+01:00")
        #expect(Self.texts(after, "time") == ["16 Uhr", "17 Uhr", "18 Uhr", "19 Uhr", "20 Uhr", "21 Uhr"])
        let morning = Self.columns(at: "2026-12-17T06:30:00+01:00")
        #expect(Self.texts(morning, "time") == ["6 Uhr", "7 Uhr", "8 Uhr", "8:10", "9 Uhr", "10 Uhr"])
        #expect(Self.texts(morning, "condition")[3] == "Sonnenaufgang")
        #expect(Self.texts(morning, "symbol")[3] == "sunrise.fill")
        #expect(Self.texts(morning, "icon")[3] == "weather.sunrise")
    }

    @Test func sunsetInTheLastAvailableHourUsesThatHoursTemperature() {
        var report = Self.hourlyReport()
        let sunset = Fixtures.date("2026-12-17T23:58:00+01:00")
        report.days[1].sunset = sunset
        let evening = Self.columns(at: "2026-12-17T20:30:00+01:00", in: report)
        #expect(Self.texts(evening, "time") == ["20 Uhr", "21 Uhr", "22 Uhr", "23 Uhr", "23:58", "–"])
        #expect(evening["weather.hour5.temperature"]?.value == .number(47))
        let last = Self.columns(at: "2026-12-17T23:57:00+01:00", in: report)
        #expect(Self.texts(last, "time") == ["23 Uhr", "23:58", "–", "–", "–", "–"])
        #expect(last["weather.hour1.time"]?.expiresAt == sunset)
        let past = Self.columns(at: "2026-12-17T23:59:00+01:00", in: report)
        #expect(Self.texts(past, "time") == ["23 Uhr", "–", "–", "–", "–", "–"])
    }

    @Test func sunsetOnTheHourFollowsItsHourColumn() {
        var report = Self.hourlyReport()
        report.days[1].sunset = Fixtures.date("2026-12-17T23:00:00+01:00")
        let points = Self.columns(at: "2026-12-17T22:30:00+01:00", in: report)
        #expect(Self.texts(points, "time") == ["22 Uhr", "23 Uhr", "23:00", "–", "–", "–"])
        #expect(points["weather.hour3.icon"]?.value == .text("weather.sunset"))
        #expect(points["weather.hour3.temperature"]?.value == .number(47))
    }

    @Test func noSunEventOrAnEventBeyondTheForecastAddsNoColumns() {
        var report = Self.hourlyReport()
        report.days[1].sunrise = nil
        report.days[1].sunset = nil
        let morning = Self.columns(at: "2026-12-17T06:00:00+01:00", in: report)
        #expect(Self.texts(morning, "time") == ["6 Uhr", "7 Uhr", "8 Uhr", "9 Uhr", "10 Uhr", "11 Uhr"])
        report.days[1].sunset = Fixtures.date("2026-12-18T00:00:00+01:00")
        let evening = Self.columns(at: "2026-12-17T22:30:00+01:00", in: report)
        #expect(Self.texts(evening, "time") == ["22 Uhr", "23 Uhr", "–", "–", "–", "–"])
    }

    /// Open-Meteo's placeholders: polar night puts sunrise and sunset at the day's timestamp, midnight sun puts
    /// sunrise there and sunset at the next day's. Timestamps use the request's fixed offset, even across a DST change.
    static func polarReport(zone: String, offset: Int, days: [TimeInterval], sunrise: [TimeInterval], sunset: [TimeInterval]) throws -> WeatherReport {
        let hours = (0..<6).map { days[0] - 3600 + Double($0) * 3600 }
        let json = """
        {"latitude":0,"longitude":0,"timezone":"\(zone)","utc_offset_seconds":\(offset),
         "hourly":{"time":\(hours),"temperature_2m":[1,2,3,4,5,6],"weather_code":[0,0,0,0,0,0],"is_day":[1,1,1,1,1,1]},
         "daily":{"time":\(days),"temperature_2m_max":[1,2],"temperature_2m_min":[0,1],
                  "precipitation_probability_max":[0,0],"sunrise":\(sunrise),"sunset":\(sunset)}}
        """
        return try WeatherData.decode(Data(json.utf8), fetchedAt: Date(timeIntervalSince1970: days[0]))
    }

    static func expectNoSunEvents(_ report: WeatherReport, zone: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        #expect(report.days.allSatisfy { $0.sunrise == nil && $0.sunset == nil })
        for hour in report.hours {
            let points = WeatherData.points(report, at: hour.start.addingTimeInterval(1800), timeZone: timeZone, locale: Fixtures.german)
            #expect(points["weather.sunrise"] == nil)
            #expect(points["weather.sunset"] == nil)
            #expect(!Self.texts(points, "time").contains { $0.contains(":") })
        }
    }

    @Test func polarNightAndMidnightSunAddNoSunEvents() throws {
        let polarNight = try Self.polarReport(zone: "Arctic/Longyearbyen", offset: 3600, days: [1797375600, 1797462000],
                                              sunrise: [1797375600, 1797462000], sunset: [1797375600, 1797462000])
        try Self.expectNoSunEvents(polarNight, zone: "Arctic/Longyearbyen")
        let midnightSun = try Self.polarReport(zone: "Antarctica/Troll", offset: 0, days: [1797379200, 1797465600],
                                               sunrise: [1797379200, 1797465600], sunset: [1797465600, 1797552000])
        try Self.expectNoSunEvents(midnightSun, zone: "Antarctica/Troll")
        let evening = WeatherData.points(midnightSun, at: Date(timeIntervalSince1970: 1797379200 + 1800),
                                         timeZone: .gmt, locale: Fixtures.german)
        #expect(Self.texts(evening, "time") == ["0 Uhr", "1 Uhr", "2 Uhr", "3 Uhr", "4 Uhr", "–"])
    }

    @Test func polarPlaceholdersOnADSTFallBackDayAddNoSunEvents() throws {
        // 2026-10-25 in Longyearbyen and 2026-11-01 in Iqaluit, sent with the standard offset that starts that night.
        let longyearbyen = try Self.polarReport(zone: "Arctic/Longyearbyen", offset: 3600, days: [1792882800, 1792969200],
                                                sunrise: [1792882800, 1792969200], sunset: [1792882800, 1792969200])
        try Self.expectNoSunEvents(longyearbyen, zone: "Arctic/Longyearbyen")
        let iqaluit = try Self.polarReport(zone: "America/Iqaluit", offset: -18000, days: [1793509200, 1793595600],
                                           sunrise: [1793509200, 1793595600], sunset: [1793595600, 1793682000])
        try Self.expectNoSunEvents(iqaluit, zone: "America/Iqaluit")
    }

    @Test func aRealSunriseAtTheDaysTimestampStays() throws {
        let report = try Self.polarReport(zone: "Antarctica/Troll", offset: 0, days: [1797379200, 1797465600],
                                          sunrise: [1797379200, 1797465600], sunset: [1797440000, 1797526400])
        #expect(report.days[0].sunrise == Date(timeIntervalSince1970: 1797379200))
        #expect(report.days[0].sunset == Date(timeIntervalSince1970: 1797440000))
    }

    @Test func morningHoursOmitLeadingZeroesAndUseLocalDayPeriods() {
        var report = Self.hourlyReport()
        report.days[1].sunrise = Fixtures.date("2026-12-17T06:05:00+01:00")
        let morning = "2026-12-17T06:02:00+01:00"
        #expect(Self.texts(Self.columns(at: morning, in: report), "time")[0...1] == ["6 Uhr", "6:05"])
        let korean = Locale(identifier: "ko_KR")
        let sunrise = Self.columns(at: morning, in: report, locale: korean)
        #expect(Self.texts(sunrise, "time")[0...1] == ["오전 6시", "오전 6:05"])
        let sunset = Self.columns(at: "2026-12-17T16:10:00+01:00", in: report, locale: korean)
        #expect(Self.texts(sunset, "time")[0...1] == ["오후 4시", "오후 4:26"])
    }

    @Test func hourlyColumnsEndWithTheForecast() {
        #expect(Self.columns(at: "2026-12-18T00:00:00+01:00").isEmpty)
        let lastTwo = Self.columns(at: "2026-12-17T22:30:00+01:00")
        #expect(Self.texts(lastTwo, "time") == ["22 Uhr", "23 Uhr", "–", "–", "–", "–"])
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
            "calendar.next2.title": DataPoint(.text("Old"), updatedAt: now),
            DataKey.stepsToday: DataPoint(.number(5), updatedAt: now),
        ])
        snapshot.replace([.calendar: ["calendar.next.title": DataPoint(.text("New"), updatedAt: now, expiresAt: now.addingTimeInterval(60))]])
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
    @Test func providerKeysAreRegistered() throws {
        let now = Date(timeIntervalSince1970: 1_765_534_000)
        let calendar = Calendar(identifier: .gregorian)
        let events = (0..<4).map {
            CalendarEvent(title: "E\($0)", start: now.addingTimeInterval(Double($0) * 3600 - 1800),
                          end: now.addingTimeInterval(Double($0) * 3600 + 1800), location: "Place", calendar: "Personal", color: "#FFFFFF")
        } + [CalendarEvent(title: "Later", start: now.addingTimeInterval(7200), end: now.addingTimeInterval(9000), calendar: "Personal")]
        let shifts = (0..<7).map {
            CalendarEvent(title: "Früh", start: now.addingTimeInterval(Double($0) * 86_400 + 3600),
                          end: now.addingTimeInterval(Double($0) * 86_400 + 7200), calendar: "Familie")
        }
        let upcoming = (0..<9).map {
            CalendarEvent(title: "U\($0)", start: now.addingTimeInterval(Double($0) * 3600), end: now.addingTimeInterval(Double($0) * 3600 + 1800),
                          location: "Place", calendar: "Personal", color: "#FFFFFF")
        }
        let reminders = (0..<4).map { ReminderItem(title: "R\($0)", due: now.addingTimeInterval(Double($0) * 3600), dueHasTime: true, list: "L") }
        let birthdays = (1...4).map { Birthday(name: "B\($0)", month: 12, day: 13 + $0, year: 1990) }
        let sources: [SystemDataKey.Source: [String: DataPoint]] = [
            .calendar: CalendarData.points(events, at: now, calendar: calendar)
                .merging(CalendarData.points(events, at: now.addingTimeInterval(-3600), calendar: calendar)) { new, _ in new },
            .upcoming: UpcomingData.points(upcoming, at: now, calendar: calendar),
            .shifts: ShiftData.points(shifts, at: now, calendar: calendar),
            .reminders: ReminderData.points(reminders, at: now, calendar: calendar),
            .contacts: BirthdayData.points(birthdays, at: now, timeZone: Fixtures.berlin),
            .location: Place(latitude: 1, longitude: 2, locality: "A", name: "B", updatedAt: now).points,
            .weather: WeatherData.points(try WeatherData.decode(Data(WeatherDataTests.json.utf8), fetchedAt: now), at: now)
                .merging(WeatherDataTests.columns(at: "2026-12-16T14:30:00+01:00")) { new, _ in new },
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

struct ShiftDataTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return calendar
    }()

    func event(_ title: String, _ start: String, _ end: String, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(title: title, start: Fixtures.date(start), end: Fixtures.date(end), isAllDay: allDay, calendar: "Familie & Partner")
    }

    func values(_ events: [CalendarEvent], at date: String) -> [String: DataValue] {
        ShiftData.points(events, at: Fixtures.date(date), calendar: calendar).mapValues(\.value)
    }

    @Test func detectsShiftTitles() {
        let shifts = ["Früh 6:00 - 13:30 Uhr": "Früh", "Spät 13:00 - 20:30 Uhr": "Spät", "Nacht 20:15 - 06:15 Uhr": "Nacht",
                      "  nacht 20:15 - 6:15 Uhr": "nacht", "S3P 17:00 - 0:30 Uhr": "S3P", "T4P 10:00 - 17:30 Uhr": "T4P",
                      "Bereitschaft": "Bereitschaft", "Früh-Dienst": "Früh"]
        for (title, kind) in shifts {
            #expect(ShiftData.kind(of: title) == kind, "\(title)")
        }
        for title in ["Urlaub", "Urlaub Mama", "Tamara 16 Uhr", "Elena, Jasmina", "Frühstück bei Melissa", "Tapas essen",
                      "Nachtisch", "S3P", "S3P Treffen", "ABC 10:00", "A1 10", "ab1 10:00", "S3PXY 10:00", "123 10:00"] {
            #expect(ShiftData.kind(of: title) == nil, "\(title)")
        }
    }

    @Test func nextShiftsDaysAndStrip() {
        let events = [
            event("Früh 6:00 - 13:30 Uhr", "2026-12-12T05:00:00Z", "2026-12-12T12:30:00Z"),
            event("Frühstück bei Melissa", "2026-12-13T08:00:00Z", "2026-12-13T10:00:00Z"),
            event("S3P 17:00 - 0:30 Uhr", "2026-12-13T16:00:00Z", "2026-12-13T23:30:00Z"),
            event("Urlaub", "2026-12-14T23:00:00Z", "2026-12-15T23:00:00Z", allDay: true),
            event("Bereitschaft", "2026-12-15T23:00:00Z", "2026-12-16T23:00:00Z", allDay: true),
            event("Nacht 20:15 - 06:15 Uhr", "2026-12-18T19:15:00Z", "2026-12-19T05:15:00Z"),
            event("Spät 13:00 - 20:30 Uhr", "2026-12-20T12:00:00Z", "2026-12-20T19:30:00Z"),
        ]
        let values = values(events, at: "2026-12-12T13:00:00Z")
        #expect(values["shift.next.kind"] == .text("S3P"))
        #expect(values["shift.next.title"] == .text("S3P 17:00 - 0:30 Uhr"))
        #expect(values["shift.next.start"] == .date(Fixtures.date("2026-12-13T16:00:00Z")))
        #expect(values["shift.next.end"] == .date(Fixtures.date("2026-12-13T23:30:00Z")))
        #expect(values["shift.next.days"] == .number(1))
        #expect(values["shift.next.calendar"] == .text("Familie & Partner"))
        #expect(values["shift.next2.kind"] == .text("Bereitschaft"))
        #expect(values["shift.next2.days"] == .number(4))
        #expect(values["shift.next3.kind"] == .text("Nacht"))
        #expect(values["shift.next3.days"] == .number(6))
        #expect(values["shift.day1.kind"] == .text("Früh"))
        #expect(values["shift.day2.kind"] == .text("S3P"))
        #expect(values["shift.day3.kind"] == nil)
        #expect(values["shift.day5.kind"] == .text("Bereitschaft"))
        #expect(values["shift.day7.kind"] == .text("Nacht"))
        #expect(values["shift.count7d"] == .number(4))
        let expiry = ShiftData.points(events, at: Fixtures.date("2026-12-12T13:00:00Z"), calendar: calendar)["shift.next.kind"]?.expiresAt
        #expect(expiry == Fixtures.date("2026-12-12T23:00:00Z"))
    }

    @Test func runningShiftStaysNextUntilItEnds() {
        let events = [
            event("Nacht 20:15 - 6:15 Uhr", "2026-12-11T19:15:00Z", "2026-12-12T05:15:00Z"),
            event("Spät 13:00 - 20:30 Uhr", "2026-12-12T12:00:00Z", "2026-12-12T19:30:00Z"),
        ]
        let running = ShiftData.points(events, at: Fixtures.date("2026-12-12T03:00:00Z"), calendar: calendar)
        #expect(running["shift.next.kind"]?.value == .text("Nacht"))
        #expect(running["shift.next.days"]?.value == .number(0))
        #expect(running["shift.next2.kind"]?.value == .text("Spät"))
        #expect(running["shift.day1.kind"]?.value == .text("Spät"))
        #expect(running["shift.count7d"]?.value == .number(1))
        #expect(running["shift.next.kind"]?.expiresAt == Fixtures.date("2026-12-12T05:15:00Z"))
        let after = values(events, at: "2026-12-12T06:00:00Z")
        #expect(after["shift.next.kind"] == .text("Spät"))
        #expect(after["shift.next2.kind"] == nil)
    }
}

struct UpcomingDataTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        return calendar
    }()

    func event(_ title: String, _ start: String, _ end: String, allDay: Bool = false, location: String? = nil) -> CalendarEvent {
        CalendarEvent(title: title, start: Fixtures.date(start), end: Fixtures.date(end), isAllDay: allDay, location: location,
                      calendar: "Privat", color: "#FF0000")
    }

    func values(_ events: [CalendarEvent], at date: String) -> [String: DataValue] {
        UpcomingData.points(events, at: Fixtures.date(date), calendar: calendar).mapValues(\.value)
    }

    @Test func listsEventsByDayAllDayFirstWithoutShifts() {
        let events = [
            event("Zahnarzt", "2026-12-13T09:00:00Z", "2026-12-13T10:00:00Z", location: "Praxis"),
            event("Früh 6:00 - 13:30 Uhr", "2026-12-12T05:00:00Z", "2026-12-12T12:30:00Z"),
            event("S3P 17:00 - 0:30 Uhr", "2026-12-13T16:00:00Z", "2026-12-13T23:30:00Z"),
            event("Geburtstag Oma", "2026-12-12T23:00:00Z", "2026-12-13T23:00:00Z", allDay: true),
            event("Frühstück bei Melissa", "2026-12-12T08:00:00Z", "2026-12-12T09:00:00Z"),
            event("Vorbei", "2026-12-12T07:00:00Z", "2026-12-12T07:30:00Z"),
            event("Silvester", "2026-12-31T18:00:00Z", "2026-12-31T23:00:00Z"),
        ]
        let values = values(events, at: "2026-12-12T08:00:00Z")
        #expect(values["calendar.upcoming1.title"] == .text("Frühstück bei Melissa"))
        #expect(values["calendar.upcoming1.days"] == .number(0))
        #expect(values["calendar.upcoming1.allDay"] == .number(0))
        #expect(values["calendar.upcoming1.location"] == nil)
        #expect(values["calendar.upcoming2.title"] == .text("Geburtstag Oma"))
        #expect(values["calendar.upcoming2.allDay"] == .number(1))
        #expect(values["calendar.upcoming2.days"] == .number(1))
        #expect(values["calendar.upcoming3.title"] == .text("Zahnarzt"))
        #expect(values["calendar.upcoming3.start"] == .date(Fixtures.date("2026-12-13T09:00:00Z")))
        #expect(values["calendar.upcoming3.end"] == .date(Fixtures.date("2026-12-13T10:00:00Z")))
        #expect(values["calendar.upcoming3.location"] == .text("Praxis"))
        #expect(values["calendar.upcoming3.calendar"] == .text("Privat"))
        #expect(values["calendar.upcoming3.color"] == .text("#FF0000"))
        #expect(values["calendar.upcoming4.title"] == nil)
        #expect(values["calendar.upcoming.count"] == .number(3))
        let expiry = UpcomingData.points(events, at: Fixtures.date("2026-12-12T08:00:00Z"), calendar: calendar)["calendar.upcoming1.title"]?.expiresAt
        #expect(expiry == Fixtures.date("2026-12-12T09:00:00Z"))
    }

    @Test func runningEventReadsTodayAndSlotsStopAtEight() {
        let running = event("Urlaub", "2026-12-10T23:00:00Z", "2026-12-14T23:00:00Z", allDay: true)
        let later = (1...10).map { event("T\($0)", "2026-12-\(12 + $0)T10:00:00Z", "2026-12-\(12 + $0)T11:00:00Z") }
        let values = values([running] + later, at: "2026-12-12T08:00:00Z")
        #expect(values["calendar.upcoming1.title"] == .text("Urlaub"))
        #expect(values["calendar.upcoming1.days"] == .number(0))
        #expect(values["calendar.upcoming2.title"] == .text("T1"))
        #expect(values["calendar.upcoming8.title"] == .text("T7"))
        #expect(values["calendar.upcoming8.days"] == .number(7))
        #expect(values["calendar.upcoming9.title"] == nil)
        #expect(values["calendar.upcoming.count"] == .number(11))
    }

    @Test func windowEndsAfterFourteenDays() {
        let events = [
            event("Letzter Tag", "2026-12-25T10:00:00Z", "2026-12-25T11:00:00Z"),
            event("Zu spät", "2026-12-26T10:00:00Z", "2026-12-26T11:00:00Z"),
        ]
        let values = values(events, at: "2026-12-12T08:00:00Z")
        #expect(values["calendar.upcoming1.days"] == .number(13))
        #expect(values["calendar.upcoming.count"] == .number(1))
    }

    @Test func upcomingKeysBelongToTheirOwnSource() {
        #expect(SystemDataKey.Source.of(key: "calendar.upcoming1.title") == .upcoming)
        #expect(SystemDataKey.Source.of(key: "calendar.upcoming.count") == .upcoming)
        #expect(SystemDataKey.Source.of(key: "calendar.next.title") == .calendar)
        var snapshot = DataSnapshot()
        let now = Fixtures.date("2026-12-12T08:00:00Z")
        snapshot.replace([.upcoming: ["calendar.upcoming.count": DataPoint(.number(2), updatedAt: now)]])
        snapshot.replace([.calendar: ["calendar.today.count": DataPoint(.number(1), updatedAt: now)]])
        #expect(snapshot.points["calendar.upcoming.count"]?.value == .number(2))
        #expect(snapshot.points["calendar.today.count"]?.value == .number(1))
    }
}
