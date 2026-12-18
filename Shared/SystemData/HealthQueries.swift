import Foundation

/// What HealthKit gave for the health, workouts and sleep queries: the app reads it and caches the query values for
/// widgets, which cannot read HealthKit while the phone is locked. Each part is nil while it could not be read.
public struct HealthQueryInputs: Sendable {
    /// Per health query, its values for the window it had when read.
    public var series: [HealthQuery: HealthSeries]
    public var workouts: HealthSamples<WorkoutEntry>?
    public var sleep: HealthSamples<SleepSample>?

    public init(series: [HealthQuery: HealthSeries] = [:], workouts: HealthSamples<WorkoutEntry>? = nil,
                sleep: HealthSamples<SleepSample>? = nil) {
        self.series = series
        self.workouts = workouts
        self.sleep = sleep
    }
}

/// Samples read from `since` until the time they were read.
public struct HealthSamples<Item: Sendable>: Sendable {
    public var since: Date
    public var items: [Item]

    public init(since: Date, items: [Item]) {
        self.since = since
        self.items = items
    }
}

/// What to read from HealthKit for a set of apps' queries.
public struct HealthQueryRequest: Sendable {
    public var health: Set<HealthQuery>
    /// The earliest start any workouts query needs, nil without one.
    public var workoutsSince: Date?
    public var sleepSince: Date?

    public init(_ apps: [MiniAppManifest], at date: Date, calendar: Calendar) {
        health = Set(apps.flatMap { $0.parsedQueries(HealthQuery.self) })
        workoutsSince = apps.flatMap { $0.parsedQueries(WorkoutsQuery.self) }.map { $0.start(at: date, calendar: calendar) }.min()
        sleepSince = apps.flatMap { $0.parsedQueries(SleepQuery.self) }.map { $0.readStart(at: date, calendar: calendar) }.min()
    }

    public var isEmpty: Bool { health.isEmpty && workoutsSince == nil && sleepSince == nil }
}

/// A health query's values when it was read: one per bucket, oldest first, and one for the whole window, as HealthKit
/// computes the statistic (`HealthQuery.statistic`); nil where there is no data.
public struct HealthSeries: Hashable, Sendable {
    public var start: Date
    public var values: [Double?]
    public var whole: Double?

    public init(start: Date, values: [Double?], whole: Double?) {
        self.start = start
        self.values = values
        self.whole = whole
    }
}

private func day(_ offset: Int, from date: Date, _ calendar: Calendar) -> Date {
    calendar.date(byAdding: .day, value: offset, to: date) ?? date.addingTimeInterval(Double(offset) * 86_400)
}

/// `"source": "health"`: one Health type's statistic over the last `days` days (today included), or a series of
/// `buckets` days or calendar weeks, oldest first. Values are in the type's fixed unit, as `health.<type>.*` keys.
public struct HealthQuery: QuerySource, Hashable {
    public enum Aggregate: String, CaseIterable, Sendable {
        case sum, avg, min, max, latest, count, duration
    }

    public enum Bucket: String, CaseIterable, Sendable {
        case day, week
    }

    /// What HealthKit computes per bucket for the aggregate.
    public enum Statistic: Sendable {
        case sum, average, minimum, maximum, mostRecent
        /// Category types: Orbit counts entries or their time from the samples.
        case entries
    }

    public static let name = "health"
    public static let permission: Permission? = .health
    public static let fields: [String: DataKey.Kind] = ["date": .date, "value": .number]
    public static let summary: [String: DataKey.Kind] = ["value": .number]
    public static let maxDays = 90
    public static let maxBuckets = 31

    public var type: HealthType
    public var aggregate: Aggregate
    public var days: Int
    public var bucket: Bucket?
    public var limit: Int

    public init(params: [String: QueryValue]) throws {
        var reader = QueryParams(params)
        let id = reader.text("type")
        let aggregate = reader.text("aggregate")
        let days = reader.integer("days", in: 1...Self.maxDays, default: 0)
        let bucket = reader.text("bucket")
        let buckets = reader.integer("buckets", in: 1...Self.maxBuckets, default: 0)
        let found = id.flatMap(DataCatalog.healthType(id:))
        if id == nil {
            reader.fail("type", "missing required field; use a Health type id from docs/data-bindings.json, such as stepCount")
        } else if found == nil {
            reader.fail("type", "must be a quantity or category type id from docs/data-bindings.json, such as stepCount or heartRate")
        }
        type = found ?? DataCatalog.healthTypes[0]
        let allowed = Self.aggregates(for: type)
        if let aggregate, found != nil, !allowed.map(\.rawValue).contains(aggregate) {
            reader.fail("aggregate", "\(type.id) is \(Self.kindName(type)); use one of \(allowed.map(\.rawValue).joined(separator: ", "))")
        }
        self.aggregate = aggregate.flatMap(Aggregate.init(rawValue:)).flatMap { allowed.contains($0) ? $0 : nil } ?? allowed[0]
        self.bucket = bucket.flatMap(Bucket.init(rawValue:))
        if bucket != nil, self.bucket == nil { reader.fail("bucket", "must be one of day, week") }
        if bucket != nil, days > 0 { reader.fail("days", "a bucketed query covers its buckets; leave out days") }
        if bucket == nil, buckets > 0 { reader.fail("buckets", "needs bucket (day or week)") }
        self.days = self.bucket == nil ? max(days, 1) : 0
        limit = self.bucket == nil ? 1 : buckets > 0 ? buckets : 7
        try reader.finish()
    }

    public static func aggregates(for type: HealthType) -> [Aggregate] {
        switch type.sample {
        case .quantity(cumulative: true, _): [.sum, .avg]
        case .quantity(cumulative: false, _): [.avg, .min, .max, .latest]
        case .category: [.count, .duration]
        }
    }

    private static func kindName(_ type: HealthType) -> String {
        switch type.sample {
        case .quantity(cumulative: true, _): "a cumulative quantity"
        case .quantity(cumulative: false, _): "a discrete quantity"
        case .category: "a category"
        }
    }

    public var statistic: Statistic {
        switch aggregate {
        case .sum: .sum
        case .avg: type.isCumulative ? .sum : .average
        case .min: .minimum
        case .max: .maximum
        case .latest: .mostRecent
        case .count, .duration: .entries
        }
    }

    /// The buckets at a date, oldest first; the last ends at the end of today. Without `bucket`, one: the window.
    public func buckets(at date: Date, calendar: Calendar) -> [DateInterval] {
        let today = calendar.startOfDay(for: date)
        let tomorrow = day(1, from: today, calendar)
        switch bucket {
        case nil:
            return [DateInterval(start: day(1 - days, from: today, calendar), end: tomorrow)]
        case .day:
            return (0..<limit).reversed().map { offset in
                DateInterval(start: day(-offset, from: today, calendar), end: day(1 - offset, from: today, calendar))
            }
        case .week:
            let week = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? day(-6, from: today, calendar)
            return (0..<limit).reversed().map { offset in
                let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: week) ?? day(-7 * offset, from: week, calendar)
                let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) ?? day(7, from: start, calendar)
                return DateInterval(start: start, end: min(end, tomorrow))
            }
        }
    }

    /// A category type's series from its samples, which the reader fetched over the whole window.
    public func series(entries: [CategoryEntry], at date: Date, calendar: Calendar) -> HealthSeries {
        let buckets = buckets(at: date, calendar: calendar)
        let counted = entries.filter { type.counts(categoryValue: $0.value) }
        func value(_ interval: DateInterval) -> Double {
            let range = interval.start..<interval.end
            return aggregate == .duration
                ? HealthAggregates.coveredTime(counted, in: range)
                : Double(counted.filter { range.contains($0.start) }.count)
        }
        let whole = DateInterval(start: buckets[0].start, end: buckets[buckets.count - 1].end)
        return HealthSeries(start: whole.start, values: buckets.map(value), whole: value(whole))
    }

    public func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows? {
        let buckets = buckets(at: date, calendar: calendar)
        guard let series = inputs.health?.series[self], series.start == buckets[0].start, series.values.count == buckets.count else {
            return nil
        }
        func value(_ raw: Double?, over interval: DateInterval) -> DataValue? {
            let empty: Double? = statistic == .sum || statistic == .entries ? 0 : nil
            guard var number = raw ?? empty else { return nil }
            if aggregate == .avg, type.isCumulative {
                number /= Double(max(1, calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 1))
            }
            return .number(number)
        }
        let rows = zip(buckets, series.values).map { interval, raw -> [String: DataValue] in
            var row: [String: DataValue] = ["date": .date(interval.start)]
            row["value"] = value(raw, over: interval)
            return row
        }
        var summary: [String: DataValue] = [:]
        summary["value"] = value(series.whole, over: DateInterval(start: buckets[0].start, end: buckets[buckets.count - 1].end))
        return QueryRows(rows: rows, total: rows.count, changes: [buckets[buckets.count - 1].end], summary: summary)
    }
}

extension HealthType {
    var isCumulative: Bool {
        if case .quantity(cumulative: true, _) = sample { true } else { false }
    }
}

/// One workout from HealthKit; energy in kcal, distance in meters, duration in seconds.
public struct WorkoutEntry: Hashable, Sendable {
    public var activity: String
    public var start: Date
    public var end: Date
    public var duration: TimeInterval
    public var activeEnergy: Double
    public var distance: Double?

    public init(activity: String, start: Date, end: Date, duration: TimeInterval, activeEnergy: Double, distance: Double?) {
        self.activity = activity
        self.start = start
        self.end = end
        self.duration = duration
        self.activeEnergy = activeEnergy
        self.distance = distance
    }
}

/// `"source": "workouts"`: the workouts that started in the last `days` days (today included), newest first,
/// optionally of one activity.
public struct WorkoutsQuery: QuerySource {
    public static let name = "workouts"
    public static let permission: Permission? = .health
    public static let fields: [String: DataKey.Kind] = [
        "type": .text, "start": .date, "end": .date, "duration": .number, "activeEnergy": .number, "distance": .number,
    ]
    public static let displays: [String: DataDisplay] = ["duration": .duration, "activeEnergy": .energy, "distance": .distance]
    /// Activity names as `health.workout.lastType` gives them, by their lowercased form.
    static let activities = Dictionary(DataCatalog.workoutActivityNames.values.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })

    public var days: Int
    public var activity: String?
    public var limit: Int

    public init(params: [String: QueryValue]) throws {
        var reader = QueryParams(params)
        days = reader.integer("days", in: 1...HealthQuery.maxDays, default: 7)
        let name = reader.text("activity")
        activity = name.flatMap { Self.activities[$0.lowercased()] }
        if let name, activity == nil {
            reader.fail("activity", "\"\(name)\" is not a workout activity; use a name such as Running, Cycling or Yoga")
        }
        limit = reader.integer("limit", in: 1...20, default: 5)
        try reader.finish()
    }

    public func start(at date: Date, calendar: Calendar) -> Date {
        day(1 - days, from: calendar.startOfDay(for: date), calendar)
    }

    public func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows? {
        let start = start(at: date, calendar: calendar)
        guard let workouts = inputs.health?.workouts, workouts.since <= start else { return nil }
        let matching = workouts.items
            .filter { $0.start >= start && $0.start <= date && (activity == nil || $0.activity == activity) }
            .sorted { ($0.start, $0.end) > ($1.start, $1.end) }
        let rows = matching.prefix(limit).map { workout -> [String: DataValue] in
            var row: [String: DataValue] = [
                "type": .text(workout.activity), "start": .date(workout.start), "end": .date(workout.end),
                "duration": .number(workout.duration), "activeEnergy": .number(workout.activeEnergy),
            ]
            row["distance"] = workout.distance.map(DataValue.number)
            return row
        }
        return QueryRows(rows: rows, total: matching.count, changes: [day(1, from: calendar.startOfDay(for: date), calendar)])
    }
}

/// `"source": "sleep"`: the last `nights` nights, oldest first, each the longest sleep that ended on that day.
public struct SleepQuery: QuerySource {
    public static let name = "sleep"
    public static let permission: Permission? = .health
    public static let fields: [String: DataKey.Kind] = [
        "date": .date, "asleep": .number, "inBed": .number, "deep": .number, "rem": .number, "core": .number,
        "awake": .number, "bedtime": .date, "wakeTime": .date,
    ]
    public static let displays: [String: DataDisplay] = [
        "asleep": .duration, "inBed": .duration, "deep": .duration, "rem": .duration, "core": .duration, "awake": .duration,
    ]

    public var nights: Int
    public var limit: Int { nights }

    public init(params: [String: QueryValue]) throws {
        var reader = QueryParams(params)
        nights = reader.integer("nights", in: 1...14, default: 7)
        try reader.finish()
    }

    func firstDay(at date: Date, calendar: Calendar) -> Date {
        day(1 - nights, from: calendar.startOfDay(for: date), calendar)
    }

    public func readStart(at date: Date, calendar: Calendar) -> Date {
        day(-1, from: firstDay(at: date, calendar: calendar), calendar)
    }

    public func rows(_ inputs: QueryInputs, at date: Date, calendar: Calendar) -> QueryRows? {
        guard let sleep = inputs.health?.sleep, sleep.since <= readStart(at: date, calendar: calendar) else { return nil }
        var longest: [Date: SleepSession] = [:]
        for session in SleepAnalysis.sessions(from: sleep.items) where session.end <= date && session.asleep > 0 {
            let day = calendar.startOfDay(for: session.end)
            if session.asleep > longest[day]?.asleep ?? 0 { longest[day] = session }
        }
        let first = firstDay(at: date, calendar: calendar)
        let rows = (0..<nights).map { offset -> [String: DataValue] in
            let night = day(offset, from: first, calendar)
            guard let session = longest[night] else {
                return ["date": .date(night), "asleep": .number(0), "inBed": .number(0), "deep": .number(0), "rem": .number(0),
                        "core": .number(0), "awake": .number(0)]
            }
            return [
                "date": .date(night), "asleep": .number(session.asleep), "inBed": .number(session.inBed),
                "deep": .number(session.duration(.deep)), "rem": .number(session.duration(.rem)),
                "core": .number(session.duration(.core)), "awake": .number(session.duration(.awake)),
                "bedtime": .date(session.start), "wakeTime": .date(session.end),
            ]
        }
        let total = (0..<nights).filter { longest[day($0, from: first, calendar)] != nil }.count
        return QueryRows(rows: rows, total: total, changes: [day(nights, from: first, calendar)])
    }
}
