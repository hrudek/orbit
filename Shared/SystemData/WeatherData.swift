import Foundation

public struct WeatherReport: Codable, Hashable, Sendable {
    public struct Hour: Codable, Hashable, Sendable {
        public var start: Date
        public var temperature: Double?
        public var code: Int?
        public var isDay: Bool
        public var precipitation: Double?
    }

    public struct Day: Codable, Hashable, Sendable {
        public var start: Date
        public var high: Double?
        public var low: Double?
        public var precipitation: Double?
        public var sunrise: Date?
        public var sunset: Date?
        var end: Date?
    }

    public var latitude: Double
    public var longitude: Double
    public var fetchedAt: Date
    public var hours: [Hour]
    public var days: [Day]

    public init(latitude: Double, longitude: Double, fetchedAt: Date, hours: [Hour], days: [Day]) {
        self.latitude = latitude
        self.longitude = longitude
        self.fetchedAt = fetchedAt
        self.hours = hours
        self.days = days
    }
}

public enum WeatherData {
    public static func forecastURL(latitude: Double, longitude: Double) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: rounded(latitude)),
            URLQueryItem(name: "longitude", value: rounded(longitude)),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day,precipitation_probability"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: "2"),
        ]
        return components.url!
    }

    private static func rounded(_ degrees: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), degrees)
    }

    private struct Response: Decodable {
        struct Hourly: Decodable {
            var time: [TimeInterval]
            var temperature2m: [Double?]
            var weatherCode: [Int?]
            var isDay: [Int?]
            var precipitationProbability: [Double?]?

            enum CodingKeys: String, CodingKey {
                case time, temperature2m = "temperature_2m", weatherCode = "weather_code", isDay = "is_day"
                case precipitationProbability = "precipitation_probability"
            }
        }

        struct Daily: Decodable {
            var time: [TimeInterval]
            var temperature2mMax: [Double?]
            var temperature2mMin: [Double?]
            var precipitationProbabilityMax: [Double?]
            var sunrise: [TimeInterval?]
            var sunset: [TimeInterval?]

            enum CodingKeys: String, CodingKey {
                case time, sunrise, sunset, temperature2mMax = "temperature_2m_max", temperature2mMin = "temperature_2m_min"
                case precipitationProbabilityMax = "precipitation_probability_max"
            }
        }

        var latitude: Double
        var longitude: Double
        var hourly: Hourly
        var daily: Daily
        var timezone: String?
        var utcOffsetSeconds: Int?

        enum CodingKeys: String, CodingKey {
            case latitude, longitude, hourly, daily, timezone
            case utcOffsetSeconds = "utc_offset_seconds"
        }
    }

    public static func decode(_ data: Data, fetchedAt: Date) throws -> WeatherReport {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let hourly = response.hourly
        let daily = response.daily
        func at<T>(_ values: [T?], _ index: Int) -> T? { index < values.count ? values[index] : nil }
        let hours = hourly.time.indices.map { index in
            WeatherReport.Hour(start: Date(timeIntervalSince1970: hourly.time[index]),
                               temperature: at(hourly.temperature2m, index),
                               code: at(hourly.weatherCode, index),
                               isDay: at(hourly.isDay, index) != 0,
                               precipitation: at(hourly.precipitationProbability ?? [], index))
        }
        // Open-Meteo uses the request's fixed UTC offset for every daily timestamp, even across a DST change.
        let offset = response.utcOffsetSeconds.flatMap(TimeZone.init(secondsFromGMT:))
        var local = Calendar(identifier: .gregorian)
        local.timeZone = response.timezone.flatMap(TimeZone.init(identifier:)) ?? offset ?? .gmt
        var api = local
        api.timeZone = offset ?? local.timeZone
        let days = daily.time.indices.map { index in
            let raw = daily.time[index]
            let next = index + 1 < daily.time.count ? daily.time[index + 1] : raw + 86_400
            var sunrise = at(daily.sunrise, index)
            var sunset = at(daily.sunset, index)
            // Polar night reports both at the day's own timestamp, midnight sun sunrise there and sunset at the next day's.
            if sunrise == raw && (sunset == raw || sunset == next) {
                sunrise = nil
                sunset = nil
            }
            let timestamp = Date(timeIntervalSince1970: raw)
            let date = api.dateComponents([.year, .month, .day], from: timestamp)
            let start = local.date(from: date) ?? timestamp
            return WeatherReport.Day(start: start,
                                     high: at(daily.temperature2mMax, index),
                                     low: at(daily.temperature2mMin, index),
                                     precipitation: at(daily.precipitationProbabilityMax, index),
                                     sunrise: sunrise.map(Date.init(timeIntervalSince1970:)),
                                     sunset: sunset.map(Date.init(timeIntervalSince1970:)),
                                     end: local.dateInterval(of: .day, for: start)?.end)
        }
        return WeatherReport(latitude: response.latitude, longitude: response.longitude, fetchedAt: fetchedAt,
                             hours: hours, days: days)
    }

    public static let forecastColumns = 6

    public static func points(_ report: WeatherReport, at date: Date, timeZone: TimeZone = .autoupdatingCurrent,
                              locale: Locale = .autoupdatingCurrent) -> [String: DataPoint] {
        var points: [String: DataPoint] = ["weather.updated": DataPoint(.date(report.fetchedAt), updatedAt: report.fetchedAt)]
        func temperature(_ key: String, _ celsius: Double?, expiresAt: Date) {
            guard let celsius else { return }
            points[key] = DataPoint(.number(celsius), updatedAt: report.fetchedAt, expiresAt: expiresAt)
        }

        if let index = report.hours.lastIndex(where: { $0.start <= date }), date < report.hours[index].start.addingTimeInterval(3600) {
            let hour = report.hours[index]
            let end = hour.start.addingTimeInterval(3600)
            temperature("weather.temperature", hour.temperature, expiresAt: end)
            if let code = hour.code {
                let condition = WeatherCondition(code: code).presentation(isDay: hour.isDay, locale: locale)
                points["weather.code"] = DataPoint(.number(Double(code)), updatedAt: report.fetchedAt, expiresAt: end)
                points["weather.condition"] = DataPoint(.text(condition.text), updatedAt: report.fetchedAt, expiresAt: end)
                points["weather.icon"] = DataPoint(.text(condition.icon), updatedAt: report.fetchedAt, expiresAt: end)
                points["weather.symbol"] = DataPoint(.text(condition.symbol), updatedAt: report.fetchedAt, expiresAt: end)
            }
        }
        if let index = report.days.lastIndex(where: { $0.start <= date }) {
            let day = report.days[index]
            let end = index + 1 < report.days.count ? report.days[index + 1].start : day.end ?? day.start.addingTimeInterval(86_400)
            if date < end {
                temperature("weather.high", day.high, expiresAt: end)
                temperature("weather.low", day.low, expiresAt: end)
                if let precipitation = day.precipitation {
                    points["weather.precipitation"] = DataPoint(.number(precipitation / 100), updatedAt: report.fetchedAt, expiresAt: end)
                }
                for (event, time) in sunEvents(on: day) {
                    points["weather.\(event.rawValue)"] = DataPoint(.date(time), updatedAt: report.fetchedAt, expiresAt: end)
                }
            }
        }
        points.merge(hourlyPoints(report, at: date, timeZone: timeZone, locale: locale)) { $1 }
        return points
    }

    private struct Column {
        var start: Date
        var hour: WeatherReport.Hour
        var sun: SunEvent?
    }

    private enum SunEvent: String {
        case sunrise, sunset

        func text(locale: Locale) -> String {
            let german = locale.language.languageCode == "de"
            return switch self {
            case .sunrise: german ? "Sonnenaufgang" : "Sunrise"
            case .sunset: german ? "Sonnenuntergang" : "Sunset"
            }
        }
    }

    private static func sunEvents(on day: WeatherReport.Day) -> [(SunEvent, Date)] {
        var events: [(SunEvent, Date)] = []
        if let sunrise = day.sunrise { events.append((.sunrise, sunrise)) }
        if let sunset = day.sunset { events.append((.sunset, sunset)) }
        return events
    }

    static func hourlyPoints(_ report: WeatherReport, at date: Date, timeZone: TimeZone, locale: Locale) -> [String: DataPoint] {
        let hours = report.hours.drop(while: { $0.start.addingTimeInterval(3600) <= date }).prefix(forecastColumns)
        guard let current = hours.first, current.start <= date else { return [:] }
        var columns = hours.map { Column(start: $0.start, hour: $0, sun: nil) }
        var expiry = current.start.addingTimeInterval(3600)
        for day in report.days {
            for (event, time) in sunEvents(on: day) where time > date {
                guard let hour = hours.last(where: { $0.start <= time }), time < hour.start.addingTimeInterval(3600) else { continue }
                columns.append(Column(start: time, hour: hour, sun: event))
                expiry = min(expiry, time)
            }
        }
        columns.sort { ($0.start, $0.sun == nil ? 0 : 1) < ($1.start, $1.sun == nil ? 0 : 1) }

        let twelveHour = locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven
        // 12-hour locales get their own order and day period ("오전 6시"); 24-hour ones the bare hour, German ones
        // with "Uhr" ("13 Uhr") as the iOS Weather widget shows it.
        let hourFormat = if twelveHour {
            DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "h a"
        } else {
            locale.language.languageCode == "de" ? "H 'Uhr'" : "H"
        }
        let minuteFormat = twelveHour ? DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: locale) ?? "h:mm a" : "H:mm"
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        var values: [String: DataValue] = [:]
        for (index, column) in columns.prefix(forecastColumns).enumerated() {
            let slot = "weather.hour\(index + 1)"
            if let sun = column.sun {
                formatter.dateFormat = minuteFormat
                values["\(slot).symbol"] = .text("\(sun.rawValue).fill")
                values["\(slot).icon"] = .text("weather.\(sun.rawValue)")
                values["\(slot).condition"] = .text(sun.text(locale: locale))
            } else {
                formatter.dateFormat = hourFormat
                if let code = column.hour.code {
                    let condition = WeatherCondition(code: code).presentation(isDay: column.hour.isDay, locale: locale)
                    values["\(slot).symbol"] = .text(condition.symbol)
                    values["\(slot).icon"] = .text(condition.icon)
                    values["\(slot).condition"] = .text(condition.text)
                }
            }
            values["\(slot).time"] = .text(formatter.string(from: column.start))
            if let temperature = column.hour.temperature { values["\(slot).temperature"] = .number(temperature) }
            if let precipitation = column.hour.precipitation { values["\(slot).precipitation"] = .number(precipitation / 100) }
        }
        return values.mapValues { DataPoint($0, updatedAt: report.fetchedAt, expiresAt: expiry) }
    }
}

public struct WeatherCondition: Hashable, Sendable {
    public let code: Int

    public init(code: Int) {
        self.code = code
    }

    func presentation(isDay: Bool, locale: Locale) -> (text: String, symbol: String, icon: String) {
        let german = locale.language.languageCode == "de"
        let (english, deutsch, symbol, icon): (String, String, String, String) = switch code {
        case 0 where isDay: ("Sunny", "Sonnig", "sun.max.fill", "clear-day")
        case 0: ("Clear", "Klar", "moon.stars.fill", "clear-night")
        case 1 where isDay: ("Mostly sunny", "Meist sonnig", "cloud.sun.fill", "partly-day")
        case 1: ("Mostly clear", "Meist klar", "cloud.moon.fill", "partly-night")
        case 2: ("Partly cloudy", "Teils bewölkt", isDay ? "cloud.sun.fill" : "cloud.moon.fill", isDay ? "partly-day" : "partly-night")
        case 3: ("Cloudy", "Bewölkt", "cloud.fill", "cloud")
        case 45...48: ("Fog", "Nebel", "cloud.fog.fill", "fog")
        case 51...57: ("Drizzle", "Nieselregen", "cloud.drizzle.fill", "drizzle")
        case 61...67: ("Rain", "Regen", "cloud.rain.fill", "rain")
        case 71...77: ("Snow", "Schnee", "cloud.snow.fill", "snow")
        case 80...82: ("Showers", "Schauer", "cloud.rain.fill", "rain")
        case 85...86: ("Snow showers", "Schneeschauer", "cloud.snow.fill", "snow")
        case 95...: ("Thunderstorm", "Gewitter", "cloud.bolt.fill", "storm")
        default: ("Unknown", "Unbekannt", "cloud.fill", "cloud")
        }
        return (german ? deutsch : english, symbol, "weather.\(icon)")
    }
}
