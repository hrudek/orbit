import Foundation

/// A 2-day Open-Meteo forecast for one place, in °C. Hours and days come with their own start, so a
/// cached report still answers for a later widget entry.
public struct WeatherReport: Codable, Hashable, Sendable {
    public struct Hour: Codable, Hashable, Sendable {
        public var start: Date
        public var temperature: Double?
        public var code: Int?
        public var isDay: Bool
    }

    public struct Day: Codable, Hashable, Sendable {
        public var start: Date
        public var high: Double?
        public var low: Double?
        /// Percent, 0…100.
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
    /// Coordinates are rounded to 0.01° (about 1 km) before they leave the device.
    public static func forecastURL(latitude: Double, longitude: Double) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: rounded(latitude)),
            URLQueryItem(name: "longitude", value: rounded(longitude)),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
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

            enum CodingKeys: String, CodingKey {
                case time, temperature2m = "temperature_2m", weatherCode = "weather_code", isDay = "is_day"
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
                               isDay: at(hourly.isDay, index) != 0)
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

    /// The `weather.*` keys at `date`, temperatures in °C: the hour and day of the report that contain
    /// it. Hourly values expire with their hour, daily ones with their day.
    public static func points(_ report: WeatherReport, at date: Date) -> [String: DataPoint] {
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
        return points
    }
}

/// A WMO weather interpretation code (as Open-Meteo reports it) with a German description and SF Symbol.
public struct WeatherCondition: Hashable, Sendable {
    public let code: Int
    public let text: String
    private let daySymbol: String
    private let nightSymbol: String

    public init(code: Int) {
        self.code = code
        let (text, day, night): (String, String, String?) = switch code {
        case 0: ("Klar", "sun.max.fill", "moon.stars.fill")
        case 1: ("Überwiegend klar", "sun.max.fill", "moon.fill")
        case 2: ("Teilweise bewölkt", "cloud.sun.fill", "cloud.moon.fill")
        case 3: ("Bedeckt", "cloud.fill", nil)
        case 45: ("Nebel", "cloud.fog.fill", nil)
        case 48: ("Nebel mit Reif", "cloud.fog.fill", nil)
        case 51: ("Leichter Nieselregen", "cloud.drizzle.fill", nil)
        case 53: ("Nieselregen", "cloud.drizzle.fill", nil)
        case 55: ("Starker Nieselregen", "cloud.drizzle.fill", nil)
        case 56, 57: ("Gefrierender Nieselregen", "cloud.sleet.fill", nil)
        case 61: ("Leichter Regen", "cloud.rain.fill", nil)
        case 63: ("Regen", "cloud.rain.fill", nil)
        case 65: ("Starker Regen", "cloud.heavyrain.fill", nil)
        case 66, 67: ("Gefrierender Regen", "cloud.sleet.fill", nil)
        case 71: ("Leichter Schneefall", "cloud.snow.fill", nil)
        case 73: ("Schneefall", "cloud.snow.fill", nil)
        case 75: ("Starker Schneefall", "snowflake", nil)
        case 77: ("Schneegriesel", "cloud.snow.fill", nil)
        case 80: ("Leichte Regenschauer", "cloud.sun.rain.fill", "cloud.moon.rain.fill")
        case 81: ("Regenschauer", "cloud.rain.fill", nil)
        case 82: ("Heftige Regenschauer", "cloud.heavyrain.fill", nil)
        case 85: ("Leichte Schneeschauer", "cloud.snow.fill", nil)
        case 86: ("Schneeschauer", "cloud.snow.fill", nil)
        case 95: ("Gewitter", "cloud.bolt.fill", nil)
        case 96, 99: ("Gewitter mit Hagel", "cloud.bolt.rain.fill", nil)
        default: ("Unbekannt", "cloud.fill", nil)
        }
        self.text = text
        daySymbol = day
        nightSymbol = night ?? day
    }

    public func symbol(isDay: Bool) -> String {
        isDay ? daySymbol : nightSymbol
    }
}
