import CoreMotion
import Foundation
import HealthKit
import os

@MainActor
final class StepCounter {
    var publish: ([String: DataPoint]) -> Void = { _ in }
    var goal = DataKey.defaultStepGoal

    private let health = HealthStepSource()
    private let pedometer = CMPedometer()
    private var day = Calendar.current.startOfDay(for: .now)
    private var healthSteps: Double = 0
    private var pedometerSteps: Double = 0
    private var observing = false
    private var live = false

    func requestAuthorization() async {
        guard health.isAvailable else { return }
        do {
            try await health.requestAuthorization()
        } catch {
            Logger.orbit.error("HealthKit authorization failed: \(error.localizedDescription)")
        }
    }

    /// Registers the HealthKit observer and background delivery once per process.
    func startObserving() {
        guard health.isAvailable, !observing else { return }
        observing = true
        health.observe { [weak self] in
            await self?.refresh()
        }
    }

    func refresh() async {
        rollOverIfNeeded()
        guard health.isAvailable else { return }
        let start = day
        do {
            let steps = try await health.steps(since: start)
            guard start == day else { return }
            healthSteps = steps
            publishSteps()
        } catch {
            Logger.orbit.error("Reading steps from HealthKit failed: \(error.localizedDescription)")
        }
    }

    func startLiveUpdates() {
        guard CMPedometer.isStepCountingAvailable() else { return }
        live = true
        pedometer.stopUpdates()
        let start = day
        pedometer.startUpdates(from: start, withHandler: Self.pedometerHandler { [weak self] steps in
            self?.pedometerUpdated(steps, since: start)
        })
    }

    func stopLiveUpdates() {
        live = false
        pedometer.stopUpdates()
    }

    /// Built outside the main actor: CoreMotion calls it on its own queue.
    private nonisolated static func pedometerHandler(onSteps: @escaping @MainActor (Double) -> Void) -> CMPedometerHandler {
        { data, _ in
            guard let steps = data?.numberOfSteps.doubleValue else { return }
            Task { @MainActor in onSteps(steps) }
        }
    }

    private func pedometerUpdated(_ steps: Double, since start: Date) {
        rollOverIfNeeded()
        guard start == day else { return }
        pedometerSteps = steps
        publishSteps()
    }

    private func rollOverIfNeeded() {
        let today = Calendar.current.startOfDay(for: .now)
        guard today != day else { return }
        day = today
        healthSteps = 0
        pedometerSteps = 0
        if live {
            startLiveUpdates()
        }
    }

    private func publishSteps() {
        publish(DataSnapshot.steps(max(healthSteps, pedometerSteps), goal: goal, at: .now))
    }
}

/// HealthKit access off the main actor. HKHealthStore is thread-safe.
final class HealthStepSource: @unchecked Sendable {
    private let store = HKHealthStore()
    private let stepType = HKQuantityType(.stepCount)

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: [stepType])
    }

    func steps(since start: Date) async throws -> Double {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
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

    /// Calls `onChange` whenever step samples change, also after a background launch
    /// (at most hourly, as HealthKit allows for step count).
    func observe(_ onChange: @escaping @Sendable () async -> Void) {
        let query = HKObserverQuery(sampleType: stepType, predicate: nil) { _, completion, error in
            let done = UncheckedSendable(completion)
            guard error == nil else {
                done.value()
                return
            }
            Task {
                await onChange()
                done.value()
            }
        }
        store.execute(query)
        store.enableBackgroundDelivery(for: stepType, frequency: .hourly) { _, error in
            if let error {
                Logger.orbit.error("HealthKit background delivery is off: \(error.localizedDescription)")
            }
        }
    }
}

extension Logger {
    static let orbit = Logger(subsystem: "dev.rudek.orbit", category: "data")
}

/// HealthKit's observer completion handler is not marked Sendable but may be called from any thread.
private struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
