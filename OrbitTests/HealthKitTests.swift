#if canImport(HealthKit)
import Foundation
import HealthKit
import Testing

/// Checks docs/data-bindings.json against HealthKit itself: a wrong identifier, unit or aggregation
/// would leave a key empty, and a wrong statistics option would crash the query.
struct HealthKitTests {
    @Test(arguments: DataCatalog.healthTypes)
    func everyTypeExistsWithItsUnitAndAggregation(type: HealthType) throws {
        let sampleType = try #require(HealthReader.sampleType(for: type), "\(type.identifier) is unknown")
        guard case .quantity(let cumulative, let unit) = type.sample else {
            #expect(sampleType is HKCategoryType)
            return
        }
        let quantityType = try #require(sampleType as? HKQuantityType)
        #expect(quantityType.is(compatibleWith: HKUnit(from: unit)), "\(type.identifier) is not measured in \(unit)")
        #expect((quantityType.aggregationStyle == .cumulative) == cumulative, "\(type.identifier) aggregation")
    }

    @Test func readTypesCoverEveryTypeAndSource() {
        let types = HealthReader.readTypes
        // Sleep, workouts, Activity summaries, state of mind, GAD-7, PHQ-9, ECGs, audiograms,
        // heartbeat series and six characteristics.
        #expect(HealthReader.assessmentTypes.count == 2)
        #expect(types.count == DataCatalog.healthTypes.count + 15)
        #expect(!types.contains { $0.requiresPerObjectAuthorization() })
        #expect(HealthReader.perObjectTypes.allSatisfy { $0.requiresPerObjectAuthorization() })
        #expect(types.contains(HKSampleType.stateOfMindType()))
        #expect(types.contains(HKCategoryType(.sleepAnalysis)))
        #expect(types.contains(HKObjectType.workoutType()))
        #expect(types.contains(HKCharacteristicType(.dateOfBirth)))
    }

    @Test func onlyUnansweredRemindersAreMissedDoses() {
        #expect(HealthReader.doseStatus(.taken) == .taken)
        #expect(HealthReader.doseStatus(.skipped) == .skipped)
        #expect(HealthReader.doseStatus(.notInteracted) == .missed)
        #expect(HealthReader.doseStatus(.notLogged) == .open)
        #expect(HealthReader.doseStatus(.snoozed) == .open)
    }

    @Test func aFailingPerObjectRequestDoesNotStopTheNext() async {
        let asked = Asked()
        await HealthReader.requestEach(HealthReader.perObjectTypes) { type in
            await asked.add(type.identifier)
            if type == HKObjectType.userAnnotatedMedicationType() { throw CancellationError() }
        }
        #expect(await asked.identifiers == HealthReader.perObjectTypes.map(\.identifier))
    }

    @Test func workoutNamesUseHealthKitsRawValues() {
        let names = DataCatalog.workoutActivityNames
        #expect(names[HKWorkoutActivityType.running.rawValue] == "Laufen")
        #expect(names[HKWorkoutActivityType.walking.rawValue] == "Gehen")
        #expect(names[HKWorkoutActivityType.cycling.rawValue] == "Radfahren")
        #expect(names[HKWorkoutActivityType.traditionalStrengthTraining.rawValue] == "Klassisches Krafttraining")
        #expect(names[HKWorkoutActivityType.highIntensityIntervalTraining.rawValue] == "HIIT")
        #expect(names[HKWorkoutActivityType.yoga.rawValue] == "Yoga")
        #expect(names[HKWorkoutActivityType.swimming.rawValue] == "Schwimmen")
        #expect(names[HKWorkoutActivityType.other.rawValue] == "Training")
    }

    @Test func characteristicTextsUseHealthKitsRawValues() {
        let values = DataCatalog.characteristicValues
        #expect(values[.biologicalSex]?[HKBiologicalSex.female.rawValue] == "weiblich")
        #expect(values[.bloodType]?[HKBloodType.oNegative.rawValue] == "0−")
        #expect(values[.wheelchairUse]?[HKWheelchairUse.yes.rawValue] == "ja")
        #expect(values[.activityMoveMode]?[HKActivityMoveMode.appleMoveTime.rawValue] == "Bewegungsminuten")
    }

    @Test func sleepStagesUseHealthKitsRawValues() {
        #expect(SleepSample.Stage.inBed.rawValue == HKCategoryValueSleepAnalysis.inBed.rawValue)
        #expect(SleepSample.Stage.asleepUnspecified.rawValue == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue)
        #expect(SleepSample.Stage.awake.rawValue == HKCategoryValueSleepAnalysis.awake.rawValue)
        #expect(SleepSample.Stage.core.rawValue == HKCategoryValueSleepAnalysis.asleepCore.rawValue)
        #expect(SleepSample.Stage.deep.rawValue == HKCategoryValueSleepAnalysis.asleepDeep.rawValue)
        #expect(SleepSample.Stage.rem.rawValue == HKCategoryValueSleepAnalysis.asleepREM.rawValue)
        #expect(HKCategoryValueAppleStandHour.stood.rawValue == 0)
        #expect(HKCategoryValueSeverity.notPresent.rawValue == 1)
        #expect(HKCategoryValueVaginalBleeding.none.rawValue == 5)
    }
}

private actor Asked {
    var identifiers: [String] = []

    func add(_ identifier: String) {
        identifiers.append(identifier)
    }
}
#endif
