import Foundation

/// Data keys the app's own code refers to. Every key a manifest may use is in `DataCatalog`.
public enum DataKey {
    public static let stepsToday = "health.steps.today"
    public static let stepsGoal = "health.steps.goal"
    public static let stepsProgress = "health.steps.progress"
    public static let stepsUpdated = "health.steps.updated"
    public static let dateNow = "date.now"

    public enum Kind: String, Sendable {
        case number, date, text
    }

    public static let defaultStepGoal: Double = 10_000
}

public enum DataValue: Codable, Hashable, Sendable {
    case number(Double)
    case text(String)
    case date(Date)

    public var number: Double? {
        if case .number(let value) = self { value } else { nil }
    }

    enum CodingKeys: String, CodingKey {
        case number, text, date
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try container.decodeIfPresent(Double.self, forKey: .number) {
            self = .number(value)
        } else if let value = try container.decodeIfPresent(Date.self, forKey: .date) {
            self = .date(value)
        } else {
            self = .text(try container.decode(String.self, forKey: .text))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .number(let value): try container.encode(value, forKey: .number)
        case .text(let value): try container.encode(value, forKey: .text)
        case .date(let value): try container.encode(value, forKey: .date)
        }
    }
}

/// The latest value of one provider key.
public struct DataPoint: Codable, Hashable, Sendable {
    public var value: DataValue
    public var updatedAt: Date
    /// After this the value no longer holds (e.g. today's steps at midnight).
    public var expiresAt: Date?
    /// What the key reads after `expiresAt` (today's steps: 0); without it the value reads as missing.
    public var expiredValue: DataValue?

    public init(_ value: DataValue, updatedAt: Date, expiresAt: Date? = nil, expiredValue: DataValue? = nil) {
        self.value = value
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
        self.expiredValue = expiredValue
    }
}

/// What the app last knew about every provider key. Stored in the App Group so widgets can read it.
public struct DataSnapshot: Codable, Hashable, Sendable {
    public var points: [String: DataPoint]

    public init(points: [String: DataPoint] = [:]) {
        self.points = points
    }

    /// Step values for a day; the provider writes these, previews and screenshots use them as samples.
    public static func steps(_ steps: Double, goal: Double = DataKey.defaultStepGoal, at date: Date,
                             calendar: Calendar = .current) -> [String: DataPoint] {
        let dayStart = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? date.addingTimeInterval(86_400)
        return [
            DataKey.stepsToday: DataPoint(.number(steps), updatedAt: date, expiresAt: nextDay, expiredValue: .number(0)),
            DataKey.stepsGoal: DataPoint(.number(goal), updatedAt: date),
            DataKey.stepsProgress: DataPoint(.number(goal > 0 ? steps / goal : 0), updatedAt: date, expiresAt: nextDay,
                                             expiredValue: .number(0)),
            DataKey.stepsUpdated: DataPoint(.date(date), updatedAt: date),
        ]
    }

    public mutating func merge(_ newPoints: [String: DataPoint]) {
        points.merge(newPoints) { _, new in new }
    }
}

/// Resolves bindings against a snapshot at a given moment (a widget entry's date, or now in the app).
public struct DataContext: Sendable {
    public var snapshot: DataSnapshot
    public var date: Date
    public var locale: Locale
    public var timeZone: TimeZone

    public init(snapshot: DataSnapshot, date: Date = .now, locale: Locale = .autoupdatingCurrent,
                timeZone: TimeZone = .autoupdatingCurrent) {
        self.snapshot = snapshot
        self.date = date
        self.locale = locale
        self.timeZone = timeZone
    }

    public func value(for key: String) -> DataValue? {
        if key == DataKey.dateNow {
            return .date(date)
        }
        guard let point = snapshot.points[key] else { return nil }
        if let expiresAt = point.expiresAt, date >= expiresAt {
            return point.expiredValue
        }
        return point.value
    }

    public func number(_ operand: MiniAppOperand) -> Double? {
        switch operand {
        case .constant(let value): value
        case .binding(let key): value(for: key)?.number
        }
    }

    /// `value / goal` clamped to 0...1; 0 when either is missing or the goal is not positive.
    public func fraction(value: MiniAppOperand, goal: MiniAppOperand) -> Double {
        guard let value = number(value), let goal = number(goal), goal > 0 else { return 0 }
        return min(max(value / goal, 0), 1)
    }

    public func format(_ operand: MiniAppOperand, as format: MiniAppValueFormat?) -> String {
        switch operand {
        case .constant(let value): self.format(.number(value), as: format)
        case .binding(let key): self.format(key: key, as: format)
        }
    }

    /// The value of `key` in `format`; `unit` uses the key's display from `DataCatalog`.
    public func format(key: String, as format: MiniAppValueFormat?) -> String {
        guard let value = value(for: key) else { return TextTemplate.missing }
        let binding = format == .unit ? DataCatalog.binding(for: key) : nil
        return self.format(value, as: format, display: binding?.display, symbol: binding?.symbol)
    }

    public func format(_ value: DataValue, as format: MiniAppValueFormat?, display: DataDisplay? = nil, symbol: String? = nil) -> String {
        switch value {
        case .text(let text):
            return text
        case .number(let number):
            switch format ?? .plain {
            case .unit:
                return UnitFormatter(locale: locale).string(number, display: display ?? .count, symbol: symbol)
            case .duration:
                return UnitFormatter(locale: locale).string(number, display: .duration, symbol: nil)
            case .number, .time, .date, .weekday:
                return number.formatted(.number.precision(.fractionLength(0)).locale(locale))
            case .decimal:
                return number.formatted(.number.precision(.fractionLength(1)).locale(locale))
            case .percent:
                return number.formatted(.percent.precision(.fractionLength(0)).locale(locale))
            case .plain:
                return number.formatted(.number.grouping(.never).locale(locale))
            }
        case .date(let date):
            var style = Date.FormatStyle(locale: locale, timeZone: timeZone)
            switch format ?? .plain {
            case .time: style = style.hour().minute()
            case .date: style = style.day(.twoDigits).month(.twoDigits).year()
            case .weekday: style = style.weekday(.wide)
            case .plain, .number, .decimal, .percent, .duration, .unit:
                style = style.day(.twoDigits).month(.twoDigits).year().hour().minute()
            }
            return date.formatted(style)
        }
    }
}
