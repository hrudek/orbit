import Foundation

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

public struct DataPoint: Codable, Hashable, Sendable {
    public var value: DataValue
    public var updatedAt: Date
    public var expiresAt: Date?
    public var expiredValue: DataValue?

    public init(_ value: DataValue, updatedAt: Date, expiresAt: Date? = nil, expiredValue: DataValue? = nil) {
        self.value = value
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
        self.expiredValue = expiredValue
    }
}

public struct DataSnapshot: Codable, Hashable, Sendable {
    public var points: [String: DataPoint]

    public init(points: [String: DataPoint] = [:]) {
        self.points = points
    }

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

public struct DataContext: Sendable {
    public var snapshot: DataSnapshot
    public var date: Date
    public var locale: Locale
    public var timeZone: TimeZone
    /// The item a `repeat` draws, 0-based; `index` in expressions.
    public var index: Int?

    public init(snapshot: DataSnapshot, date: Date = .now, locale: Locale = .autoupdatingCurrent,
                timeZone: TimeZone = .autoupdatingCurrent) {
        self.snapshot = snapshot
        self.date = date
        self.locale = locale
        self.timeZone = timeZone
    }

    public func with(index: Int) -> DataContext {
        var context = self
        context.index = index
        return context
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
        case .expression(let expression): if case .number(let value)? = expression.evaluate(in: self) { value } else { nil }
        }
    }

    /// Whether a component with this `when` shows: always without one, never when it is false or has no value.
    public func shows(_ when: MiniAppExpression?) -> Bool {
        when.map { $0.evaluate(in: self)?.isTruthy == true } ?? true
    }

    public func fraction(value: MiniAppOperand, goal: MiniAppOperand) -> Double {
        guard let value = number(value), let goal = number(goal), goal > 0 else { return 0 }
        return min(max(value / goal, 0), 1)
    }

    public func format(_ operand: MiniAppOperand, as format: MiniAppValueFormat?) -> String {
        switch operand {
        case .constant(let value): self.format(DataValue.number(value), as: format)
        case .binding(let key): self.format(key: key, as: format)
        case .expression(let expression): expression.text(in: self, as: format) ?? TextTemplate.missing
        }
    }

    public func format(_ value: MiniAppValue, as format: MiniAppValueFormat?) -> String {
        switch value {
        case .number(let number): self.format(DataValue.number(number), as: format)
        case .text(let text): text
        case .bool: MiniAppExpression.plainText(value, timeZone: timeZone)
        case .date(let date): self.format(DataValue.date(date), as: format)
        }
    }

    public func format(key: String, as format: MiniAppValueFormat?) -> String {
        guard let value = value(for: key) else { return TextTemplate.missing }
        let format = format ?? .plain
        let binding = DataCatalog.binding(for: key)
        if binding?.source == .system(.weather), binding?.display == .temperature, let celsius = value.number {
            let degrees = celsius == 0 ? 0 : celsius
            if format == .plain || format == .number || format == .unit {
                return UnitFormatter(locale: locale).weatherTemperature(degrees, withUnit: format == .unit)
            }
            return self.format(.number(degrees), as: format)
        }
        return self.format(value, as: format, display: binding?.display ?? MiniAppQueries.display(of: key), symbol: binding?.symbol)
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
