import HealthKit

/// HealthKit access for today's step count. HKHealthStore is thread-safe, hence the unchecked Sendable.
final class StepReader: @unchecked Sendable {
    private let store = HKHealthStore()
    private let stepType = HKQuantityType(.stepCount)

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func needsAuthorization() async -> Bool {
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: [stepType])
        return status == .shouldRequest
    }

    func requestAuthorization() async -> Bool {
        do {
            try await store.requestAuthorization(toShare: [], read: [stepType])
            return true
        } catch {
            return false
        }
    }

    func todaysSteps() async -> Int? {
        let start = Calendar.current.startOfDay(for: .now)
        let samples = HKSamplePredicate.quantitySample(
            type: stepType,
            predicate: HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate))
        let query = HKStatisticsQueryDescriptor(predicate: samples, options: .cumulativeSum)
        do {
            let statistics = try await query.result(for: store)
            return Int(statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0)
        } catch let error as HKError where error.code == .errorNoData {
            return 0
        } catch {
            return nil
        }
    }

    /// Calls `onChange` whenever new step samples arrive, also with the app in the background (at most hourly on watchOS).
    func observe(_ onChange: @escaping @Sendable () async -> Void) async {
        let query = HKObserverQuery(sampleType: stepType, predicate: nil) { _, completion, error in
            let done = ObserverCompletion(call: completion)
            guard error == nil else {
                done.call()
                return
            }
            Task {
                await onChange()
                done.call()
            }
        }
        store.execute(query)
        try? await store.enableBackgroundDelivery(for: stepType, frequency: .hourly)
    }
}

/// HealthKit must hear back once the update is handled; this carries its handler into the Task.
private struct ObserverCompletion: @unchecked Sendable {
    let call: () -> Void
}
