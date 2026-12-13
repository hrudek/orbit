import Foundation

/// One sleep analysis sample, independent of HealthKit.
public struct SleepSample: Hashable, Sendable {
    /// `HKCategoryValueSleepAnalysis` raw values.
    public enum Stage: Int, Sendable {
        case inBed = 0, asleepUnspecified = 1, awake = 2, core = 3, deep = 4, rem = 5

        /// Where samples from several sources overlap, the higher rank decides. Awake ranks highest:
        /// when any source saw the owner awake, that time is awake, even if another source scored
        /// it as a sleep stage.
        var rank: Int {
            switch self {
            case .inBed: 0
            case .asleepUnspecified: 1
            case .core, .deep, .rem: 2
            case .awake: 3
            }
        }

        var isAsleep: Bool {
            switch self {
            case .asleepUnspecified, .core, .deep, .rem: true
            case .inBed, .awake: false
            }
        }
    }

    public var start: Date
    public var end: Date
    public var stage: Stage

    public init(start: Date, end: Date, stage: Stage) {
        self.start = start
        self.end = end
        self.stage = stage
    }
}

/// One sleep session: samples from every source merged so that no moment counts twice.
public struct SleepSession: Hashable, Sendable {
    public var start: Date
    public var end: Date
    /// Seconds per stage; `asleepUnspecified` is sleep without stage data.
    public var durations: [SleepSample.Stage: TimeInterval]

    public var asleep: TimeInterval {
        durations.filter { $0.key.isAsleep }.values.reduce(0, +)
    }

    /// Time any sample covers: in bed, asleep or awake.
    public var inBed: TimeInterval {
        durations.values.reduce(0, +)
    }

    public func duration(_ stage: SleepSample.Stage) -> TimeInterval {
        durations[stage] ?? 0
    }
}

public enum SleepAnalysis {
    /// Samples less than this apart belong to one session.
    public static let sessionGap: TimeInterval = 60 * 60
    /// A session with this much sleep is a main sleep, not a nap.
    public static let mainSleep: TimeInterval = 3 * 60 * 60

    /// Merges overlapping samples (awake wins over a stage, a stage over unspecified sleep, that over
    /// in bed) and splits them into sessions, oldest first.
    public static func sessions(from samples: [SleepSample]) -> [SleepSession] {
        let samples = samples.filter { $0.end > $0.start }
        let boundaries = Set(samples.flatMap { [$0.start, $0.end] }).sorted()
        var sessions: [SleepSession] = []
        var current: SleepSession?
        for (start, end) in zip(boundaries, boundaries.dropFirst()) {
            let covering = samples.filter { $0.start <= start && $0.end >= end }
            guard let stage = covering.map(\.stage).max(by: { ($0.rank, $0.rawValue) < ($1.rank, $1.rawValue) }) else { continue }
            if var session = current, start.timeIntervalSince(session.end) < sessionGap {
                session.end = end
                session.durations[stage, default: 0] += end.timeIntervalSince(start)
                current = session
            } else {
                if let current { sessions.append(current) }
                current = SleepSession(start: start, end: end, durations: [stage: end.timeIntervalSince(start)])
            }
        }
        if let current { sessions.append(current) }
        return sessions
    }

    /// Last night: the latest session that ended in the 24 hours before `now` with at least
    /// `mainSleep` asleep, else the longest one that ended in that time.
    public static func lastNight(from samples: [SleepSample], now: Date) -> SleepSession? {
        let recent = sessions(from: samples).filter { $0.end <= now && $0.end > now.addingTimeInterval(-86_400) }
        return recent.last { $0.asleep >= mainSleep } ?? recent.max { $0.asleep < $1.asleep }
    }

    /// Average sleep per night over the 7 days up to `now`: the longest session ending on each
    /// calendar day, averaged over the days that have one.
    public static func averageAsleep(from samples: [SleepSample], now: Date, calendar: Calendar) -> TimeInterval? {
        guard let first = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) else { return nil }
        var longest: [Date: TimeInterval] = [:]
        for session in sessions(from: samples) where session.end >= first && session.end <= now && session.asleep > 0 {
            let day = calendar.startOfDay(for: session.end)
            longest[day] = max(longest[day] ?? 0, session.asleep)
        }
        guard !longest.isEmpty else { return nil }
        return longest.values.reduce(0, +) / Double(longest.count)
    }
}
