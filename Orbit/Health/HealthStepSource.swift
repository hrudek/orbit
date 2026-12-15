import Foundation
import HealthKit

final class HealthStepSource: @unchecked Sendable {
    let store = HKHealthStore()
    let stepType = HKQuantityType(.stepCount)

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    // HealthKit never tells whether reading was allowed: a denied read returns no samples.
    func authorizationRequested() async -> Bool {
        (try? await store.statusForAuthorizationRequest(toShare: [], read: [stepType])) == .unnecessary
    }

    func steps(since start: Date) async throws -> Double {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: .now, options: [])
        let query = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: stepType, predicate: predicate),
            options: .cumulativeSum
        )
        do {
            return try await query.result(for: store)?.sumQuantity()?.doubleValue(for: .count()) ?? 0
        } catch let error as HKError where error.code == .errorNoData {
            return 0
        }
    }
}
