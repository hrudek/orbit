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
        let days = daily.time.indices.map { index in
            WeatherReport.Day(start: Date(timeIntervalSince1970: daily.time[index]),
                              high: at(daily.temperature2mMax, index),
                              low: at(daily.temperature2mMin, index),
                              precipitation: at(daily.precipitationProbabilityMax, index),
                              sunrise: at(daily.sunrise, index).map(Date.init(timeIntervalSince1970:)),
                              sunset: at(daily.sunset, index).map(Date.init(timeIntervalSince1970:)))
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
                let condition = WeatherCondition(code: code)
                points["weather.code"] = DataPoint(.number(Double(code)), updatedAt: report.fetchedAt, expiresAt: end)
                points["weather.condition"] = DataPoint(.text(condition.text), updatedAt: report.fetchedAt, expiresAt: end)
                points["weather.symbol"] = DataPoint(.text(condition.symbol(isDay: hour.isDay)), updatedAt: report.fetchedAt, expiresAt: end)
            }
        }
        if let index = report.days.lastIndex(where: { $0.start <= date }) {
            let day = report.days[index]
            let end = index + 1 < report.days.count ? report.days[index + 1].start : day.start.addingTimeInterval(86_400)
            if date < end {
                temperature("weather.high", day.high, expiresAt: end)
                temperature("weather.low", day.low, expiresAt: end)
                if let precipitation = day.precipitation {
                    points["weather.precipitation"] = DataPoint(.number(precipitation / 100), updatedAt: report.fetchedAt, expiresAt: end)
                }
                if let sunrise = day.sunrise { points["weather.sunrise"] = DataPoint(.date(sunrise), updatedAt: report.fetchedAt, expiresAt: end) }
                if let sunset = day.sunset { points["weather.sunset"] = DataPoint(.date(sunset), updatedAt: report.fetchedAt, expiresAt: end) }
            }
        }
        points.merge(hourlyPoints(report, at: date, timeZone: timeZone, locale: locale)) { $1 }
        return points
    }

    private struct Column {
        var start: Date
        var hour: WeatherReport.Hour
        var sun: (text: String, symbol: String)?
    }

    /// `weather.hour1` … `weather.hour6`: the full hours after the current one, with sunrise and sunset columns
    /// that fall before the last of them, as the iOS Weather widget shows them.
    static func hourlyPoints(_ report: WeatherReport, at date: Date, timeZone: TimeZone, locale: Locale) -> [String: DataPoint] {
        let hours = report.hours.filter { $0.start > date }.prefix(forecastColumns)
        guard let last = hours.last else { return [:] }
        let sunEvents = report.days.flatMap { day in
            [day.sunrise.map { ($0, "Sunrise", "sunrise.fill") }, day.sunset.map { ($0, "Sunset", "sunset.fill") }].compactMap { $0 }
        }.filter { $0.0 > date && $0.0 <= last.start }
        var columns = hours.map { Column(start: $0.start, hour: $0, sun: nil) }
        for (time, text, symbol) in sunEvents {
            guard let hour = report.hours.last(where: { $0.start <= time }) else { continue }
            columns.append(Column(start: time, hour: hour, sun: (text, symbol)))
        }
        columns.sort { ($0.start, $0.sun == nil ? 0 : 1) < ($1.start, $1.sun == nil ? 0 : 1) }

        var hourFormat = Date.FormatStyle.dateTime.hour()
        hourFormat.timeZone = timeZone
        hourFormat.locale = locale
        var minuteFormat = Date.FormatStyle.dateTime.hour().minute()
        minuteFormat.timeZone = timeZone
        minuteFormat.locale = locale
        let currentHourEnd = report.hours.last { $0.start <= date }.map { $0.start.addingTimeInterval(3600) } ?? hours[hours.startIndex].start
        let expiry = ([currentHourEnd] + sunEvents.map(\.0)).min()

        var values: [String: DataValue] = [:]
        for (index, column) in columns.prefix(forecastColumns).enumerated() {
            let slot = "weather.hour\(index + 1)"
            let condition = column.hour.code.map(WeatherCondition.init(code:))
            if let sun = column.sun {
                values["\(slot).time"] = .text(column.start.formatted(minuteFormat))
                values["\(slot).symbol"] = .text(sun.symbol)
                values["\(slot).condition"] = .text(sun.text)
            } else {
                values["\(slot).time"] = .text(column.start.formatted(hourFormat))
                if let condition {
                    values["\(slot).symbol"] = .text(condition.symbol(isDay: column.hour.isDay))
                    values["\(slot).condition"] = .text(condition.text)
                }
            }
            if let temperature = column.hour.temperature { values["\(slot).temperature"] = .number(temperature) }
            if let precipitation = column.hour.precipitation { values["\(slot).precipitation"] = .number(precipitation / 100) }
        }
        return values.mapValues { DataPoint($0, updatedAt: report.fetchedAt, expiresAt: expiry) }
    }
}

public struct WeatherCondition: Hashable, Sendable {
    public let code: Int
    public let text: String
    private let daySymbol: String
    private let nightSymbol: String

    public init(code: Int) {
        self.code = code
        let (text, day, night): (String, String, String?) = switch code {
        case 0: ("Clear", "sun.max.fill", "moon.stars.fill")
        case 1: ("Mostly clear", "sun.max.fill", "moon.fill")
        case 2: ("Partly cloudy", "cloud.sun.fill", "cloud.moon.fill")
        case 3: ("Overcast", "cloud.fill", nil)
        case 45: ("Fog", "cloud.fog.fill", nil)
        case 48: ("Rime fog", "cloud.fog.fill", nil)
        case 51: ("Light drizzle", "cloud.drizzle.fill", nil)
        case 53: ("Drizzle", "cloud.drizzle.fill", nil)
        case 55: ("Heavy drizzle", "cloud.drizzle.fill", nil)
        case 56, 57: ("Freezing drizzle", "cloud.sleet.fill", nil)
        case 61: ("Light rain", "cloud.rain.fill", nil)
        case 63: ("Rain", "cloud.rain.fill", nil)
        case 65: ("Heavy rain", "cloud.heavyrain.fill", nil)
        case 66, 67: ("Freezing rain", "cloud.sleet.fill", nil)
        case 71: ("Light snow", "cloud.snow.fill", nil)
        case 73: ("Snow", "cloud.snow.fill", nil)
        case 75: ("Heavy snow", "snowflake", nil)
        case 77: ("Snow grains", "cloud.snow.fill", nil)
        case 80: ("Light showers", "cloud.sun.rain.fill", "cloud.moon.rain.fill")
        case 81: ("Showers", "cloud.rain.fill", nil)
        case 82: ("Heavy showers", "cloud.heavyrain.fill", nil)
        case 85: ("Light snow showers", "cloud.snow.fill", nil)
        case 86: ("Snow showers", "cloud.snow.fill", nil)
        case 95: ("Thunderstorm", "cloud.bolt.fill", nil)
        case 96, 99: ("Thunderstorm with hail", "cloud.bolt.rain.fill", nil)
        default: ("Unknown", "cloud.fill", nil)
        }
        self.text = text
        daySymbol = day
        nightSymbol = night ?? day
    }

    public func symbol(isDay: Bool) -> String {
        isDay ? daySymbol : nightSymbol
    }
}
