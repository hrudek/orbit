import Foundation

/// The time ranges Health keys aggregate over, in the device's calendar.
public struct HealthWindows: Sendable {
    public var now: Date
    public var calendar: Calendar

    public init(now: Date, calendar: Calendar = .autoupdatingCurrent) {
        self.now = now
        self.calendar = calendar
    }

    public var todayStart: Date { calendar.startOfDay(for: now) }
    public var tomorrowStart: Date { day(1) }
    public var yesterdayStart: Date { day(-1) }
    /// Start of the 7 days before today.
    public var weekAgoStart: Date { day(-7) }

    public var calendarWeekStart: Date {
        calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? day(-6)
    }

    /// `today` keys: since midnight. `7d` keys: the 7 days before today.
    public func range(for aggregation: HealthAggregation) -> Range<Date> {
        switch aggregation {
        case .today, .todayAvg, .todayMin, .todayMax, .countToday, .durationToday: todayStart..<now
        case .yesterday: yesterdayStart..<todayStart
        case .sum7d, .avg7d, .min7d, .max7d, .count7d, .duration7d: weekAgoStart..<todayStart
        case .latest, .latestDate: .distantPast..<now
        }
    }

    /// When a value of this aggregation stops holding, and what it reads afterwards.
    public func point(_ value: DataValue, for aggregation: HealthAggregation) -> DataPoint {
        switch aggregation {
        case .today, .countToday, .durationToday:
            DataPoint(value, updatedAt: now, expiresAt: tomorrowStart, expiredValue: .number(0))
        case .todayAvg, .todayMin, .todayMax, .yesterday, .sum7d, .avg7d, .min7d, .max7d, .count7d, .duration7d:
            DataPoint(value, updatedAt: now, expiresAt: tomorrowStart)
        case .latest, .latestDate:
            DataPoint(value, updatedAt: now)
        }
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: todayStart) ?? todayStart.addingTimeInterval(Double(offset) * 86_400)
    }
}

/// One category sample, independent of HealthKit.
public struct CategoryEntry: Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var value: Int

    public init(start: Date, end: Date, value: Int) {
        self.start = start
        self.end = end
        self.value = value
    }
}

public enum HealthAggregates {
    /// A category key over the entries HealthKit returned for its range; `nil` when it has no value
    /// (`latestDate` without entries).
    public static func category(_ type: HealthType, _ aggregation: HealthAggregation, entries: [CategoryEntry],
                                windows: HealthWindows) -> DataValue? {
        let range = windows.range(for: aggregation)
        let counted = entries.filter { type.counts(categoryValue: $0.value) && $0.start < range.upperBound && $0.end >= range.lowerBound }
        switch aggregation {
        case .countToday, .count7d:
            return .number(Double(counted.filter { range.contains($0.start) }.count))
        case .durationToday, .duration7d:
            return .number(coveredTime(counted, in: range))
        case .latestDate:
            return counted.map(\.start).max().map(DataValue.date)
        default:
            return nil
        }
    }

    /// Seconds the entries cover inside `range`, overlaps counted once.
    static func coveredTime(_ entries: [CategoryEntry], in range: Range<Date>) -> TimeInterval {
        let clipped = entries
            .map { (max($0.start, range.lowerBound), min($0.end, range.upperBound)) }
            .filter { $0.0 < $0.1 }
            .sorted { $0.0 < $1.0 }
        var total: TimeInterval = 0
        var current: (Date, Date)?
        for interval in clipped {
            if let open = current, interval.0 <= open.1 {
                current = (open.0, max(open.1, interval.1))
            } else {
                if let open = current { total += open.1.timeIntervalSince(open.0) }
                current = interval
            }
        }
        if let open = current { total += open.1.timeIntervalSince(open.0) }
        return total
    }

    /// The `health.sleep.*` values from the samples of the last 8 days. Last night's values read as
    /// missing 24 hours after the session ended.
    public static func sleep(_ samples: [SleepSample], windows: HealthWindows) -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        func set(_ field: SleepField, _ value: DataValue, expiresAt: Date?) {
            guard let key = DataCatalog.key(for: .sleep(field)) else { return }
            points[key] = DataPoint(value, updatedAt: windows.now, expiresAt: expiresAt)
        }
        if let night = SleepAnalysis.lastNight(from: samples, now: windows.now) {
            let expiry = night.end.addingTimeInterval(86_400)
            for field in SleepField.allCases {
                let value: DataValue? = switch field {
                case .asleep: .number(night.asleep)
                case .inBed: .number(night.inBed)
                case .bedtime: .date(night.start)
                case .wakeTime: .date(night.end)
                case .core: .number(night.duration(.core))
                case .deep: .number(night.duration(.deep))
                case .rem: .number(night.duration(.rem))
                case .awake: .number(night.duration(.awake))
                case .asleepAvg7d: nil
                }
                if let value { set(field, value, expiresAt: expiry) }
            }
        }
        if let average = SleepAnalysis.averageAsleep(from: samples, now: windows.now, calendar: windows.calendar) {
            set(.asleepAvg7d, .number(average), expiresAt: windows.tomorrowStart)
        }
        return points
    }
}
