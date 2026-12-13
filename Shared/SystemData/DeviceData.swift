import Foundation

/// What Core Motion says the person is doing; several flags can be set at once.
public enum MotionActivity: String, Codable, Sendable {
    case still, walking, running, cycling, automotive, unknown

    /// The most specific flag wins: a car stopped at a light is still `automotive`.
    public init(stationary: Bool, walking: Bool, running: Bool, cycling: Bool, automotive: Bool) {
        self = if automotive { .automotive }
            else if cycling { .cycling }
            else if running { .running }
            else if walking { .walking }
            else if stationary { .still }
            else { .unknown }
    }

    public var text: String {
        switch self {
        case .still: "Still"
        case .walking: "Walking"
        case .running: "Running"
        case .cycling: "Cycling"
        case .automotive: "Driving"
        case .unknown: "Unknown"
        }
    }

    public var symbol: String {
        switch self {
        case .still: "figure.stand"
        case .walking: "figure.walk"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .automotive: "car.fill"
        case .unknown: "questionmark.circle"
        }
    }

    /// How long an activity stays valid without a newer one; the app only sees updates while it is open.
    public static let lifetime: TimeInterval = 30 * 60

    public func points(at date: Date) -> [String: DataPoint] {
        let expiry = date.addingTimeInterval(Self.lifetime)
        return [
            "motion.activity": DataPoint(.text(text), updatedAt: date, expiresAt: expiry),
            "motion.activity.symbol": DataPoint(.text(symbol), updatedAt: date, expiresAt: expiry),
            "motion.updated": DataPoint(.date(date), updatedAt: date),
        ]
    }
}

public struct BatteryStatus: Hashable, Sendable {
    public enum State: Sendable {
        case unknown, unplugged, charging, full
    }

    /// 0…1, nil when unknown.
    public var level: Double?
    public var state: State

    public init(level: Double?, state: State) {
        self.level = level.flatMap { $0 >= 0 ? min($0, 1) : nil }
        self.state = state
    }

    public func points(at date: Date) -> [String: DataPoint] {
        let text = switch state {
        case .unknown: "Unknown"
        case .unplugged: "On battery"
        case .charging: "Charging"
        case .full: "Full"
        }
        var points = [
            "device.battery.state": DataPoint(.text(text), updatedAt: date),
            "device.battery.charging": DataPoint(.number(state == .charging || state == .full ? 1 : 0), updatedAt: date),
        ]
        if let level { points["device.battery.level"] = DataPoint(.number(level), updatedAt: date) }
        return points
    }
}

/// A reverse-geocoded location.
public struct Place: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var locality: String?
    public var name: String?
    public var updatedAt: Date

    public init(latitude: Double, longitude: Double, locality: String?, name: String?, updatedAt: Date) {
        self.latitude = latitude
        self.longitude = longitude
        self.locality = locality
        self.name = name
        self.updatedAt = updatedAt
    }

    public var points: [String: DataPoint] {
        var points = [
            "location.latitude": DataPoint(.number(latitude), updatedAt: updatedAt),
            "location.longitude": DataPoint(.number(longitude), updatedAt: updatedAt),
            "location.updated": DataPoint(.date(updatedAt), updatedAt: updatedAt),
        ]
        if let locality { points["location.place"] = DataPoint(.text(locality), updatedAt: updatedAt) }
        if let name { points["location.name"] = DataPoint(.text(name), updatedAt: updatedAt) }
        return points
    }

    /// Distance in meters on a sphere; enough to decide whether to geocode or fetch weather again.
    public func distance(toLatitude latitude: Double, longitude: Double) -> Double {
        let radians = Double.pi / 180
        let dLat = (latitude - self.latitude) * radians
        let dLon = (longitude - self.longitude) * radians
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(self.latitude * radians) * cos(latitude * radians) * sin(dLon / 2) * sin(dLon / 2)
        return 6_371_000 * 2 * atan2(a.squareRoot(), (1 - a).squareRoot())
    }
}
