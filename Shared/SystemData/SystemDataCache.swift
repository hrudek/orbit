import Foundation

/// What the app fetched for sources widgets cannot query themselves (contacts, geocoding) or should
/// not fetch every time (weather). Kept as raw data in the App Group so a widget computes the keys
/// for each of its entries; values the app last saw live (motion, battery) are in the snapshot.
public struct SystemDataCache: Codable, Hashable, Sendable {
    /// nil until the app had access to contacts.
    public var birthdays: [Birthday]?
    public var place: Place?
    public var weather: WeatherReport?

    public init(birthdays: [Birthday]? = nil, place: Place? = nil, weather: WeatherReport? = nil) {
        self.birthdays = birthdays
        self.place = place
        self.weather = weather
    }

    /// A forecast older than this, or for a place more than `weatherDistance` away, is fetched again.
    public static let weatherLifetime: TimeInterval = 30 * 60
    public static let weatherDistance: Double = 5_000

    public func weatherIsStale(at date: Date, latitude: Double, longitude: Double) -> Bool {
        guard let weather else { return true }
        let place = Place(latitude: weather.latitude, longitude: weather.longitude, locality: nil, name: nil, updatedAt: weather.fetchedAt)
        return date.timeIntervalSince(weather.fetchedAt) > Self.weatherLifetime
            || place.distance(toLatitude: latitude, longitude: longitude) > Self.weatherDistance
    }

    /// The keys of every cached source at `date`, by source; a source without data is left out.
    public func points(at date: Date, timeZone: TimeZone) -> [SystemDataKey.Source: [String: DataPoint]] {
        var points: [SystemDataKey.Source: [String: DataPoint]] = [:]
        if let birthdays { points[.contacts] = BirthdayData.points(birthdays, at: date, timeZone: timeZone) }
        if let place { points[.location] = place.points }
        if let weather { points[.weather] = WeatherData.points(weather, at: date) }
        return points
    }
}

public struct SystemDataCacheStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var shared: SystemDataCacheStore {
        SystemDataCacheStore(url: OrbitShared.containerURL.appending(path: "system-data.json", directoryHint: .notDirectory))
    }

    public func load() -> SystemDataCache {
        guard let data = try? Data(contentsOf: url) else { return SystemDataCache() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(SystemDataCache.self, from: data)) ?? SystemDataCache()
    }

    public func save(_ cache: SystemDataCache) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(cache).write(to: url, options: .atomic)
    }
}

/// One Health read: the values found and the keys whose query failed (locked device, HealthKit error).
public struct HealthRead: Sendable {
    public var points: [String: DataPoint]
    public var failed: Set<String>

    public init(points: [String: DataPoint], failed: Set<String> = []) {
        self.points = points
        self.failed = failed
    }

    /// The keys of `keys` this read answered: a failed query says nothing about whether data exists.
    public func answered(_ keys: Set<String>) -> Set<String> {
        keys.subtracting(failed)
    }
}

extension DataSnapshot {
    /// A fresh read of `keys`: their new values replace the old ones and a key the read left out goes away.
    /// Returns the keys whose value changed, appeared or went away.
    @discardableResult
    public mutating func replace(_ keys: Set<String>, with newPoints: [String: DataPoint]) -> Set<String> {
        let changed = keys.union(newPoints.keys).filter { points[$0]?.value != newPoints[$0]?.value }
        for key in keys where newPoints[key] == nil { points[key] = nil }
        merge(newPoints)
        return changed
    }

    /// Replaces every key of the given sources: keys a source no longer reports read as missing.
    public mutating func replace(_ sources: [SystemDataKey.Source: [String: DataPoint]]) {
        for source in sources.keys {
            points = points.filter { !$0.key.hasPrefix(source.prefix) }
        }
        for sourcePoints in sources.values {
            merge(sourcePoints)
        }
    }

    /// The earliest moment a system value expires after `date`, when a widget needs a new entry.
    public func nextSystemChange(after date: Date) -> Date? {
        points.filter { SystemDataKey.Source.of(key: $0.key) != nil }
            .compactMap(\.value.expiresAt)
            .filter { $0 > date }
            .min()
    }
}
