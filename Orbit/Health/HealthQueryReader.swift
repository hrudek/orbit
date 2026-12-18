import Foundation
import HealthKit
import os

extension HealthReader {
    static func sampleTypes(for request: HealthQueryRequest) -> Set<HKSampleType> {
        var types = Set(request.health.compactMap { sampleType(for: $0.type) })
        if request.workoutsSince != nil { types.insert(HKObjectType.workoutType()) }
        if request.sleepSince != nil { types.insert(HKCategoryType(.sleepAnalysis)) }
        return types
    }

    /// What the queries need from HealthKit; a part that fails to read (the phone is locked) stays nil.
    func queryInputs(for request: HealthQueryRequest, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) async -> HealthQueryInputs {
        var inputs = HealthQueryInputs()
        for query in request.health {
            do {
                inputs.series[query] = try await series(query, now: now, calendar: calendar)
            } catch {
                Logger.orbit.error("Reading the \(query.type.id) query failed: \(error.localizedDescription)")
            }
        }
        if let since = request.workoutsSince {
            do {
                let predicate = HKQuery.predicateForSamples(withStart: since, end: now, options: [])
                let workouts = try await HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: []).result(for: store)
                inputs.workouts = HealthSamples(since: since, items: workouts.map(Self.entry))
            } catch {
                Logger.orbit.error("Reading workouts for queries failed: \(error.localizedDescription)")
            }
        }
        if let since = request.sleepSince {
            do {
                inputs.sleep = HealthSamples(since: since, items: try await sleepSamples(since: since, until: now))
            } catch {
                Logger.orbit.error("Reading sleep for queries failed: \(error.localizedDescription)")
            }
        }
        return inputs
    }

    func sleepSamples(since start: Date, until end: Date) async throws -> [SleepSample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store).compactMap { sample in
            SleepSample.Stage(rawValue: sample.value).map { SleepSample(start: sample.startDate, end: sample.endDate, stage: $0) }
        }
    }

    static func activeEnergy(_ workout: HKWorkout) -> Double {
        workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
    }

    static func distance(_ workout: HKWorkout) -> Double? {
        DataCatalog.healthTypes.filter { $0.id.hasPrefix("distance") }.lazy
            .compactMap { sampleType(for: $0) as? HKQuantityType }
            .compactMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }.first
    }

    static func activityName(_ workout: HKWorkout) -> String {
        DataCatalog.workoutActivityNames[workout.workoutActivityType.rawValue] ?? "Training"
    }

    private static func entry(_ workout: HKWorkout) -> WorkoutEntry {
        WorkoutEntry(activity: activityName(workout), start: workout.startDate, end: workout.endDate, duration: workout.duration,
                     activeEnergy: activeEnergy(workout), distance: distance(workout))
    }

    private func series(_ query: HealthQuery, now: Date, calendar: Calendar) async throws -> HealthSeries {
        let buckets = query.buckets(at: now, calendar: calendar)
        let window = DateInterval(start: buckets[0].start, end: buckets[buckets.count - 1].end)
        let predicate = HKQuery.predicateForSamples(withStart: window.start, end: window.end, options: [])
        guard let sampleType = Self.sampleType(for: query.type) else { throw HKError(.errorInvalidArgument) }
        switch (query.type.sample, sampleType) {
        case (.category, let type as HKCategoryType):
            let samples = try await HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: predicate)],
                                                            sortDescriptors: []).result(for: store)
            let entries = samples.map { CategoryEntry(start: $0.startDate, end: $0.endDate, value: $0.value) }
            return query.series(entries: entries, at: now, calendar: calendar)
        case (.quantity(_, let unitName), let type as HKQuantityType):
            let unit = HKUnit(from: unitName)
            let (options, value) = Self.statistic(query.statistic)
            let sample = HKSamplePredicate.quantitySample(type: type, predicate: predicate)
            let statistics: HKStatistics? = try await noDataAsNil {
                try await HKStatisticsQueryDescriptor(predicate: sample, options: options).result(for: store)
            }
            let whole = statistics.flatMap(value)?.doubleValue(for: unit)
            guard query.bucket != nil else { return HealthSeries(start: window.start, values: [whole], whole: whole) }
            let interval = query.bucket == .week ? DateComponents(weekOfYear: 1) : DateComponents(day: 1)
            let collection: HKStatisticsCollection? = try await noDataAsNil {
                try await HKStatisticsCollectionQueryDescriptor(predicate: sample, options: options, anchorDate: window.start,
                                                                intervalComponents: interval).result(for: store)
            }
            let values = buckets.map { bucket in collection?.statistics(for: bucket.start).flatMap(value)?.doubleValue(for: unit) }
            return HealthSeries(start: window.start, values: values, whole: whole)
        default:
            throw HKError(.errorInvalidArgument)
        }
    }

    private func noDataAsNil<Value>(_ read: () async throws -> Value?) async throws -> Value? {
        do {
            return try await read()
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
    }

    private static func statistic(_ statistic: HealthQuery.Statistic) -> (HKStatisticsOptions, (HKStatistics) -> HKQuantity?) {
        switch statistic {
        case .sum: (.cumulativeSum, { $0.sumQuantity() })
        case .average: (.discreteAverage, { $0.averageQuantity() })
        case .minimum: (.discreteMin, { $0.minimumQuantity() })
        case .maximum: (.discreteMax, { $0.maximumQuantity() })
        case .mostRecent, .entries: (.mostRecent, { $0.mostRecentQuantity() })
        }
    }
}
