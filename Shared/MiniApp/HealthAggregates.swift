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
        case .latest, .latestDate, .latestValue: .distantPast..<now
        }
    }

    /// When a value of this aggregation stops holding, and what it reads afterwards.
    public func point(_ value: DataValue, for aggregation: HealthAggregation) -> DataPoint {
        switch aggregation {
        case .today, .countToday, .durationToday:
            DataPoint(value, updatedAt: now, expiresAt: tomorrowStart, expiredValue: .number(0))
        case .todayAvg, .todayMin, .todayMax, .yesterday, .sum7d, .avg7d, .min7d, .max7d, .count7d, .duration7d:
            DataPoint(value, updatedAt: now, expiresAt: tomorrowStart)
        case .latest, .latestDate, .latestValue:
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

/// One state of mind entry, independent of HealthKit; texts are German.
public struct MoodEntry: Hashable, Sendable {
    public var date: Date
    public var valence: Double
    public var feeling: String?
    public var kind: String?
    public var labels: [String]
    public var associations: [String]

    public init(date: Date, valence: Double, feeling: String?, kind: String?, labels: [String], associations: [String]) {
        self.date = date
        self.valence = valence
        self.feeling = feeling
        self.kind = kind
        self.labels = labels
        self.associations = associations
    }
}

/// Today's Activity summary, independent of HealthKit: calories in kcal, times in seconds.
public struct ActivityRings: Hashable, Sendable {
    /// Whether the Move ring counts minutes (the Move time mode) instead of calories.
    public var movesInTime: Bool
    public var activeEnergy: Double
    public var activeEnergyGoal: Double
    public var moveTime: Double
    public var moveTimeGoal: Double
    public var exerciseTime: Double
    public var exerciseGoal: Double
    public var standHours: Double
    public var standGoal: Double

    public init(movesInTime: Bool, activeEnergy: Double, activeEnergyGoal: Double, moveTime: Double, moveTimeGoal: Double,
                exerciseTime: Double, exerciseGoal: Double, standHours: Double, standGoal: Double) {
        self.movesInTime = movesInTime
        self.activeEnergy = activeEnergy
        self.activeEnergyGoal = activeEnergyGoal
        self.moveTime = moveTime
        self.moveTimeGoal = moveTimeGoal
        self.exerciseTime = exerciseTime
        self.exerciseGoal = exerciseGoal
        self.standHours = standHours
        self.standGoal = standGoal
    }
}

extension HealthAggregates {
    /// The `health.stateOfMind.*` values: the latest entry, and the entries of the 7 days before today.
    public static func stateOfMind(latest: MoodEntry?, week: [MoodEntry], windows: HealthWindows) -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        func set(_ field: StateOfMindField, _ value: DataValue?, expiresAt: Date? = nil) {
            guard let value, let key = DataCatalog.key(for: .stateOfMind(field)) else { return }
            points[key] = DataPoint(value, updatedAt: windows.now, expiresAt: expiresAt)
        }
        func text(_ list: [String]) -> DataValue? {
            list.isEmpty ? nil : .text(list.joined(separator: ", "))
        }
        if let latest {
            set(.latestValence, .number(latest.valence))
            set(.latestFeeling, latest.feeling.map(DataValue.text))
            set(.latestKind, latest.kind.map(DataValue.text))
            set(.latestLabels, text(latest.labels))
            set(.latestAssociations, text(latest.associations))
            set(.latestDate, .date(latest.date))
        }
        let range = windows.range(for: .count7d)
        let inWeek = week.filter { range.contains($0.date) }
        set(.count7d, .number(Double(inWeek.count)), expiresAt: windows.tomorrowStart)
        if !inWeek.isEmpty {
            set(.valenceAvg7d, .number(inWeek.map(\.valence).reduce(0, +) / Double(inWeek.count)), expiresAt: windows.tomorrowStart)
        }
        return points
    }

    /// The `health.activity.*` values. Calorie keys are left out in the Move time mode and the
    /// Move time keys in the calorie mode; `moveProgress` follows the mode.
    public static func activity(_ rings: ActivityRings, windows: HealthWindows) -> [String: DataPoint] {
        let move = rings.movesInTime ? (rings.moveTime, rings.moveTimeGoal) : (rings.activeEnergy, rings.activeEnergyGoal)
        var values: [(ActivityField, Double)] = [
            (.moveProgress, move.1 > 0 ? move.0 / move.1 : 0),
            (.exercise, rings.exerciseTime), (.exerciseGoal, rings.exerciseGoal),
            (.stand, rings.standHours), (.standGoal, rings.standGoal),
        ]
        values += rings.movesInTime
            ? [(.moveTime, rings.moveTime), (.moveTimeGoal, rings.moveTimeGoal)]
            : [(.move, rings.activeEnergy), (.moveGoal, rings.activeEnergyGoal)]
        var points: [String: DataPoint] = [:]
        for (field, value) in values {
            guard let key = DataCatalog.key(for: .activity(field)) else { continue }
            let today = [.move, .moveTime, .moveProgress, .exercise, .stand].contains(field)
            points[key] = DataPoint(.number(value), updatedAt: windows.now, expiresAt: today ? windows.tomorrowStart : nil,
                                    expiredValue: today ? .number(0) : nil)
        }
        return points
    }
}

/// One logged medication dose, independent of HealthKit.
public struct MedicationDose: Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case taken, skipped
        /// A scheduled dose nobody logged.
        case missed
        /// Snoozed, or its reminder was not sent yet.
        case open
    }

    /// The day it counts for: its scheduled time, or when it was logged for doses taken as needed.
    public var date: Date
    /// The medication's name; nil when it is not shared.
    public var name: String?
    public var scheduled: Bool
    public var status: Status

    public init(date: Date, name: String?, scheduled: Bool, status: Status) {
        self.date = date
        self.name = name
        self.scheduled = scheduled
        self.status = status
    }

    public init(scheduledDate: Date?, loggedAt: Date, name: String?, scheduled: Bool, status: Status) {
        self.init(date: scheduledDate ?? loggedAt, name: name, scheduled: scheduled, status: status)
    }
}

extension HealthAggregates {
    /// The `health.medications.*` values from the shared medications that are not archived and the
    /// doses of the last 30 days. Today's counts read 0 after midnight.
    public static func medications(active: [String], doses: [MedicationDose], windows: HealthWindows) -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        func set(_ field: MedicationField, _ value: DataValue?, today: Bool = false) {
            guard let value, let key = DataCatalog.key(for: .medication(field)) else { return }
            points[key] = DataPoint(value, updatedAt: windows.now, expiresAt: today ? windows.tomorrowStart : nil,
                                    expiredValue: today ? .number(0) : nil)
        }
        set(.activeCount, .number(Double(active.count)))
        set(.activeNames, active.isEmpty ? nil : .text(active.joined(separator: ", ")))
        let today = doses.filter { $0.date >= windows.todayStart && $0.date < windows.tomorrowStart }
        func count(_ include: (MedicationDose) -> Bool) -> DataValue {
            .number(Double(today.filter(include).count))
        }
        set(.todayScheduled, count(\.scheduled), today: true)
        set(.todayTaken, count { $0.status == .taken }, today: true)
        set(.todaySkipped, count { $0.status == .skipped }, today: true)
        set(.todayMissed, count { $0.scheduled && $0.status == .missed }, today: true)
        if let last = doses.filter({ $0.status == .taken && $0.date <= windows.now }).max(by: { $0.date < $1.date }) {
            set(.lastTakenName, last.name.map(DataValue.text))
            set(.lastTakenDate, .date(last.date))
        }
        return points
    }
}
