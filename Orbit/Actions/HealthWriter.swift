import Foundation
import HealthKit

/// Saves what Health actions request, and deletes only samples the same mini-app saved. Asks iOS for
/// write access per type the first time an action needs it. Runs off the main actor; HKHealthStore is thread-safe.
final class HealthWriter: @unchecked Sendable {
    private let store = HKHealthStore()
    /// Every sample Orbit saves carries the mini-app's id.
    static let miniAppKey = "OrbitMiniApp"

    func perform(_ spec: ActionSpec, _ params: [String: ActionValue], app: MiniAppManifest, journal: ActionJournal) async throws -> String {
        guard HKHealthStore.isHealthDataAvailable() else { throw ActionFailure("Health is not available on this device.") }
        if spec.id == "health.undoLast" { return try await undoLast(app: app, journal: journal) }

        let now = Date.now
        let metadata: [String: Any] = [Self.miniAppKey: app.id]
        func number(_ name: String) -> Double? { params[name]?.number }
        func text(_ name: String) -> String? { params[name]?.text }

        if let write = spec.health {
            let type = HKQuantityType(HKQuantityTypeIdentifier(rawValue: write.identifier))
            guard let value = number(write.param) else { throw ActionFailure("\(write.param) is missing") }
            try await ensureShare([type])
            let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: HKUnit(from: write.unit), doubleValue: value * write.scale),
                                          start: now, end: now, metadata: metadata)
            return try await save([sample], spec: spec, app: app, journal: journal)
        }

        switch spec.id {
        case "health.logBloodPressure":
            guard let systolic = number("systolic"), let diastolic = number("diastolic") else { throw ActionFailure("Blood pressure is missing") }
            guard systolic > diastolic else { throw ActionFailure("Systolic must be higher than diastolic.") }
            let systolicType = HKQuantityType(.bloodPressureSystolic)
            let diastolicType = HKQuantityType(.bloodPressureDiastolic)
            try await ensureShare([systolicType, diastolicType])
            let unit = HKUnit.millimeterOfMercury()
            let samples: Set<HKSample> = [
                HKQuantitySample(type: systolicType, quantity: HKQuantity(unit: unit, doubleValue: systolic), start: now, end: now, metadata: metadata),
                HKQuantitySample(type: diastolicType, quantity: HKQuantity(unit: unit, doubleValue: diastolic), start: now, end: now, metadata: metadata),
            ]
            let correlation = HKCorrelation(type: HKCorrelationType(.bloodPressure), start: now, end: now, objects: samples, metadata: metadata)
            return try await save([correlation], spec: spec, app: app, journal: journal)

        case "health.logMindfulMinutes":
            let type = HKCategoryType(.mindfulSession)
            try await ensureShare([type])
            let start = now.addingTimeInterval(-(number("minutes") ?? 1) * 60)
            let sample = HKCategorySample(type: type, value: HKCategoryValue.notApplicable.rawValue, start: start, end: now, metadata: metadata)
            return try await save([sample], spec: spec, app: app, journal: journal)

        case "health.logMood":
            let type = HKSampleType.stateOfMindType()
            try await ensureShare([type])
            let kind: HKStateOfMind.Kind = text("kind") == "dailyMood" ? .dailyMood : .momentaryEmotion
            let labels = text("label").flatMap { HealthKitNames.stateOfMindLabelByName[$0] }.map { [$0] } ?? []
            let mood = HKStateOfMind(date: now, kind: kind, valence: number("valence") ?? 0, labels: labels, associations: [], metadata: metadata)
            return try await save([mood], spec: spec, app: app, journal: journal)

        case "health.logSleep":
            let type = HKCategoryType(.sleepAnalysis)
            try await ensureShare([type])
            let end = now.addingTimeInterval(-(number("endedHoursAgo") ?? 0) * 3600)
            let start = end.addingTimeInterval(-(number("hours") ?? 0) * 3600)
            let sample = HKCategorySample(type: type, value: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, start: start, end: end,
                                          metadata: metadata)
            return try await save([sample], spec: spec, app: app, journal: journal)

        case "health.logWorkout":
            return try await logWorkout(params, now: now, spec: spec, app: app, journal: journal)

        case "health.logMenstrualFlow":
            let type = HKCategoryType(.menstrualFlow)
            try await ensureShare([type])
            guard let flow = text("flow").flatMap({ HealthKitNames.categoryValueVaginalBleedingByName[$0] }) else {
                throw ActionFailure("flow is missing")
            }
            var flowMetadata = metadata
            flowMetadata[HKMetadataKeyMenstrualCycleStart] = params["cycleStart"]?.bool ?? false
            let sample = HKCategorySample(type: type, value: flow.rawValue, start: now, end: now, metadata: flowMetadata)
            return try await save([sample], spec: spec, app: app, journal: journal)

        case "health.logSymptom":
            guard let id = text("symptom"), let healthType = DataCatalog.healthTypes.first(where: { $0.id == id }),
                  let severity = text("severity").flatMap({ HealthKitNames.categoryValueSeverityByName[$0] }) else {
                throw ActionFailure("Unknown symptom")
            }
            let type = HKCategoryType(HKCategoryTypeIdentifier(rawValue: healthType.identifier))
            try await ensureShare([type])
            let sample = HKCategorySample(type: type, value: severity.rawValue, start: now, end: now, metadata: metadata)
            return try await save([sample], spec: spec, app: app, journal: journal)

        default:
            throw ActionFailure("\(spec.id) is not supported in this version of Orbit.")
        }
    }

    private func logWorkout(_ params: [String: ActionValue], now: Date, spec: ActionSpec, app: MiniAppManifest,
                            journal: ActionJournal) async throws -> String {
        let energyType = HKQuantityType(.activeEnergyBurned)
        try await ensureShare([HKObjectType.workoutType(), energyType])
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activity(params["activity"]?.text ?? "other")
        let start = now.addingTimeInterval(-(params["minutes"]?.number ?? 1) * 60)
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        let tag: [String: Any] = [Self.miniAppKey: app.id]
        try await builder.beginCollection(at: start)
        // The energy sample carries the tag too, so undo deletes it with the workout.
        var extras: [HKSample] = []
        if let kilocalories = params["kilocalories"]?.number {
            let energy = HKQuantitySample(type: energyType, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kilocalories),
                                          start: start, end: now, metadata: tag)
            try await builder.addSamples([energy])
            extras.append(energy)
        }
        try await builder.addMetadata(tag)
        try await builder.endCollection(at: now)
        guard let workout = try await builder.finishWorkout() else { throw ActionFailure("Health did not save the workout.") }
        let saved: [HKObject] = [workout] + extras.map { $0 as HKObject }
        journal.append(ActionJournalEntry(appID: app.id, action: spec.id, kind: .health, identifiers: saved.map(\.uuid.uuidString),
                                          types: saved.map(Self.journalType)))
        return "Workout saved to Health"
    }

    static func activity(_ name: String) -> HKWorkoutActivityType {
        switch name {
        case "walking": .walking
        case "running": .running
        case "cycling": .cycling
        case "swimming": .swimming
        case "hiking": .hiking
        case "yoga": .yoga
        case "pilates": .pilates
        case "dance": .cardioDance
        case "functionalStrengthTraining": .functionalStrengthTraining
        case "traditionalStrengthTraining": .traditionalStrengthTraining
        case "highIntensityIntervalTraining": .highIntensityIntervalTraining
        case "rowing": .rowing
        case "elliptical": .elliptical
        case "stairClimbing": .stairClimbing
        case "mindAndBody": .mindAndBody
        default: .other
        }
    }

    private func save(_ objects: [HKObject], spec: ActionSpec, app: MiniAppManifest, journal: ActionJournal) async throws -> String {
        try await store.save(objects)
        var all = objects
        for case let correlation as HKCorrelation in objects {
            all.append(contentsOf: correlation.objects.map { $0 as HKObject })
        }
        journal.append(ActionJournalEntry(appID: app.id, action: spec.id, kind: .health, identifiers: all.map(\.uuid.uuidString),
                                          types: all.map(Self.journalType)))
        return "Saved to Health"
    }

    /// Asks iOS for write access to the types it was never asked for, then checks all of them.
    private func ensureShare(_ types: Set<HKSampleType>) async throws {
        if types.contains(where: { store.authorizationStatus(for: $0) == .notDetermined }) {
            try await store.requestAuthorization(toShare: types, read: [])
        }
        if types.contains(where: { store.authorizationStatus(for: $0) != .sharingAuthorized }) {
            throw ActionFailure("Orbit may not save this to Health. Turn it on in Settings › Health › Data Access & Devices › Orbit.")
        }
    }

    // MARK: Undo

    /// "quantity:<id>", "category:<id>", "correlation:<id>", "workout" or "stateOfMind".
    static func journalType(_ object: HKObject) -> String {
        switch object {
        case let sample as HKQuantitySample: "quantity:\(sample.quantityType.identifier)"
        case let sample as HKCategorySample: "category:\(sample.categoryType.identifier)"
        case let correlation as HKCorrelation: "correlation:\(correlation.correlationType.identifier)"
        case is HKWorkout: "workout"
        case is HKStateOfMind: "stateOfMind"
        default: "unknown"
        }
    }

    static func sampleType(_ journalType: String) -> HKSampleType? {
        let parts = journalType.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts.first {
        case "quantity": return parts.count == 2 ? HKQuantityType(HKQuantityTypeIdentifier(rawValue: parts[1])) : nil
        case "category": return parts.count == 2 ? HKCategoryType(HKCategoryTypeIdentifier(rawValue: parts[1])) : nil
        case "correlation": return parts.count == 2 ? HKCorrelationType(HKCorrelationTypeIdentifier(rawValue: parts[1])) : nil
        case "workout": return HKObjectType.workoutType()
        case "stateOfMind": return HKSampleType.stateOfMindType()
        default: return nil
        }
    }

    /// Deletes the newest entry this mini-app saved. HealthKit itself refuses to delete other apps' samples.
    private func undoLast(app: MiniAppManifest, journal: ActionJournal) async throws -> String {
        guard let entry = journal.last(app: app.id, kind: .health) else { throw ActionFailure("Nothing to undo.") }
        var deleted = 0
        for (identifier, type) in zip(entry.identifiers, entry.types) {
            guard let uuid = UUID(uuidString: identifier), let sampleType = Self.sampleType(type) else { continue }
            let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                HKQuery.predicateForObject(with: uuid),
                HKQuery.predicateForObjects(withMetadataKey: Self.miniAppKey, allowedValues: [app.id]),
            ])
            do {
                deleted += try await store.deleteObjects(of: sampleType, predicate: predicate)
            } catch {
                // The entry may be gone already, or its type no longer allowed.
                continue
            }
        }
        journal.remove(entry.id)
        return deleted > 0 ? "Removed the last Health entry" : "The last entry was already gone"
    }
}
