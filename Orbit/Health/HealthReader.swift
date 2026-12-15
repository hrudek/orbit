import Foundation
import HealthKit
import os

/// Reads the `health.*` keys of `DataCatalog` (except the step counter's `health.steps.*`) from
/// HealthKit, for the app and for widgets. HKHealthStore is thread-safe.
final class HealthReader: @unchecked Sendable {
    let store = HKHealthStore()

    static var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    /// Every type a mini-app can read. Types this iOS version does not know are left out.
    static var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>(DataCatalog.healthTypes.compactMap(sampleType))
        types.formUnion([HKQuantityType(.stepCount), HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(),
                         HKObjectType.activitySummaryType(), HKSampleType.stateOfMindType(), HKObjectType.electrocardiogramType(),
                         HKObjectType.audiogramSampleType(), HKSeriesType.heartbeat()])
        types.formUnion(assessmentTypes)
        types.formUnion(CharacteristicField.allCases.map(characteristicType))
        return types
    }

    /// Medications and vision prescriptions: iOS shares them only through its per-object sheet, one
    /// request per type, never with `readTypes`.
    static var perObjectTypes: [HKObjectType] {
        [HKObjectType.userAnnotatedMedicationType(), HKObjectType.visionPrescriptionType()]
    }

    static var assessmentTypes: [HKScoredAssessmentType] {
        [HKScoredAssessmentType(.GAD7), HKScoredAssessmentType(.PHQ9)]
    }

    static func sampleType(for type: HealthType) -> HKSampleType? {
        switch type.sample {
        case .quantity: HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: type.identifier))
        case .category: HKObjectType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: type.identifier))
        }
    }

    static func characteristicType(for field: CharacteristicField) -> HKCharacteristicType {
        switch field {
        case .dateOfBirth, .age: HKCharacteristicType(.dateOfBirth)
        case .biologicalSex: HKCharacteristicType(.biologicalSex)
        case .bloodType: HKCharacteristicType(.bloodType)
        case .fitzpatrickSkinType: HKCharacteristicType(.fitzpatrickSkinType)
        case .wheelchairUse: HKCharacteristicType(.wheelchairUse)
        case .activityMoveMode: HKCharacteristicType(.activityMoveMode)
        }
    }

    /// The sample types behind these keys, to observe for new data.
    static func sampleTypes(for sources: [HealthSource]) -> Set<HKSampleType> {
        Set(sources.flatMap { source -> [HKSampleType] in
            switch source {
            case .sample(let type, _): sampleType(for: type).map { [$0] } ?? []
            case .sleep: [HKCategoryType(.sleepAnalysis)]
            case .workout: [HKObjectType.workoutType()]
            case .activity: [HKQuantityType(.activeEnergyBurned), HKQuantityType(.appleMoveTime), HKQuantityType(.appleExerciseTime),
                             HKCategoryType(.appleStandHour)]
            case .stateOfMind: [HKSampleType.stateOfMindType()]
            case .assessment: assessmentTypes
            case .ecg: [HKObjectType.electrocardiogramType()]
            case .recordings: [HKObjectType.audiogramSampleType(), HKSeriesType.heartbeat()]
            case .medication: [HKObjectType.medicationDoseEventType()]
            case .visionPrescription: [HKObjectType.visionPrescriptionType()]
            case .characteristic: []
            }
        })
    }

    /// Asks once for read access to every type; iOS shows its own sheet.
    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    /// "Medikamente & Sehhilfen freigeben": iOS shows one sheet per type where the owner picks
    /// each medication and prescription to share. A failing request does not stop the next.
    func requestPerObjectAuthorization() async {
        await Self.requestEach(Self.perObjectTypes) { [store] type in
            try await store.requestPerObjectReadAuthorization(for: type, predicate: nil)
        }
    }

    static func requestEach(_ types: [HKObjectType], _ request: (HKObjectType) async throws -> Void) async {
        for type in types {
            do {
                try await request(type)
            } catch {
                Logger.orbit.error("Per-object authorization for \(type.identifier) failed: \(error.localizedDescription)")
            }
        }
    }

    /// A dose's state for the `health.medications.today.*` counts: only a reminder nobody answered is
    /// missed; a dose that is not logged yet is still open.
    static func doseStatus(_ status: HKMedicationDoseEvent.LogStatus) -> MedicationDose.Status {
        switch status {
        case .taken: .taken
        case .skipped: .skipped
        case .notInteracted: .missed
        default: .open
        }
    }

    /// Whether the app already asked for every type. HealthKit never tells whether reading was
    /// allowed: a denied type reads like one without data.
    func authorizationRequested() async -> Bool {
        (try? await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes)) == .unnecessary
    }

    /// The values of these keys at `now`. A key without data is left out; a key whose query fails
    /// (the device is locked, access is denied) too.
    func points(for sources: [String: HealthSource], now: Date = .now, calendar: Calendar = .autoupdatingCurrent) async -> [String: DataPoint] {
        await read(sources, now: now, calendar: calendar).points
    }

    /// The values of these keys at `now`, and the keys whose query failed (locked device, HealthKit error): those
    /// say nothing about whether data exists. Characteristics never count as read, their errors are not reported.
    func read(_ sources: [String: HealthSource], now: Date = .now, calendar: Calendar = .autoupdatingCurrent) async -> HealthRead {
        let failures = FailedReads()
        let points = await Self.$failures.withValue(failures) { await values(for: sources, now: now, calendar: calendar) }
        let failed = Set(sources.filter { key, source in
            failures.keys.contains(key) || failures.families.contains(source.name) || source.name == "characteristic"
        }.keys)
        return HealthRead(points: points, failed: failed)
    }

    @TaskLocal private static var failures: FailedReads?

    private static func failed(key: String? = nil, family: String? = nil) {
        if let key { failures?.keys.insert(key) }
        if let family { failures?.families.insert(family) }
    }

    private func values(for sources: [String: HealthSource], now: Date, calendar: Calendar) async -> [String: DataPoint] {
        let windows = HealthWindows(now: now, calendar: calendar)
        var points: [String: DataPoint] = [:]
        var samples: [HealthType: [(String, HealthAggregation)]] = [:]
        var families: Set<String> = []
        for (key, source) in sources {
            if case .sample(let type, let aggregation) = source {
                samples[type, default: []].append((key, aggregation))
            } else {
                families.insert(source.name)
            }
        }
        for (type, keys) in samples {
            for (key, value) in await read(type, keys, windows: windows) {
                points[key] = value
            }
        }
        if families.contains("sleep") { points.merge(await sleep(windows), uniquingKeysWith: { $1 }) }
        if families.contains("workout") { points.merge(await workouts(windows), uniquingKeysWith: { $1 }) }
        if families.contains("activity") { points.merge(await activity(windows), uniquingKeysWith: { $1 }) }
        if families.contains("characteristic") { points.merge(characteristics(windows), uniquingKeysWith: { $1 }) }
        if families.contains("stateOfMind") { points.merge(await stateOfMind(windows), uniquingKeysWith: { $1 }) }
        if families.contains("assessment") { points.merge(await assessments(windows), uniquingKeysWith: { $1 }) }
        if families.contains("ecg") { points.merge(await electrocardiograms(windows), uniquingKeysWith: { $1 }) }
        if families.contains("recordings") { points.merge(await recordings(windows), uniquingKeysWith: { $1 }) }
        if families.contains("medication") { points.merge(await medications(windows), uniquingKeysWith: { $1 }) }
        if families.contains("visionPrescription") { points.merge(await visionPrescriptions(windows), uniquingKeysWith: { $1 }) }
        return points.filter { sources[$0.key] != nil }
    }

    // MARK: Quantities and categories

    private func read(_ type: HealthType, _ keys: [(String, HealthAggregation)], windows: HealthWindows) async -> [String: DataPoint] {
        guard let sampleType = Self.sampleType(for: type) else { return [:] }
        var points: [String: DataPoint] = [:]
        for (key, aggregation) in keys {
            let value: DataValue?
            do {
                switch (type.sample, sampleType) {
                case (.quantity(let cumulative, let unit), let quantityType as HKQuantityType):
                    guard (quantityType.aggregationStyle == .cumulative) == cumulative else {
                        Logger.orbit.error("\(type.identifier) aggregates differently than docs/data-bindings.json says")
                        keys.forEach { Self.failed(key: $0.0) }
                        return [:]
                    }
                    value = try await quantity(quantityType, aggregation, unit: HKUnit(from: unit), windows: windows)
                case (.category, let categoryType as HKCategoryType):
                    value = try await category(type, categoryType, aggregation, windows: windows)
                default:
                    value = nil
                }
            } catch let error as HKError where error.code == .errorNoData {
                value = nil
            } catch {
                Logger.orbit.error("Reading \(key) failed: \(error.localizedDescription)")
                Self.failed(key: key)
                continue
            }
            if let value { points[key] = windows.point(value, for: aggregation) }
        }
        return points
    }

    private func quantity(_ type: HKQuantityType, _ aggregation: HealthAggregation, unit: HKUnit,
                          windows: HealthWindows) async throws -> DataValue? {
        let range = windows.range(for: aggregation)
        if type.aggregationStyle == .cumulative {
            guard [.today, .yesterday, .sum7d, .avg7d].contains(aggregation) else { return nil }
            let sum = try await statistics(type, .cumulativeSum, in: range)?.sumQuantity()?.doubleValue(for: unit) ?? 0
            return .number(aggregation == .avg7d ? sum / 7 : sum)
        }
        switch aggregation {
        case .latest, .latestDate:
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type)],
                                                sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
            guard let sample = try await query.result(for: store).first else { return nil }
            return aggregation == .latest ? .number(sample.quantity.doubleValue(for: unit)) : .date(sample.endDate)
        case .todayAvg, .avg7d:
            return try await statistics(type, .discreteAverage, in: range)?.averageQuantity().map { .number($0.doubleValue(for: unit)) }
        case .todayMin, .min7d:
            return try await statistics(type, .discreteMin, in: range)?.minimumQuantity().map { .number($0.doubleValue(for: unit)) }
        case .todayMax, .max7d:
            return try await statistics(type, .discreteMax, in: range)?.maximumQuantity().map { .number($0.doubleValue(for: unit)) }
        default:
            return nil
        }
    }

    private func statistics(_ type: HKQuantityType, _ options: HKStatisticsOptions, in range: Range<Date>) async throws -> HKStatistics? {
        let predicate = HKQuery.predicateForSamples(withStart: range.lowerBound, end: range.upperBound, options: [])
        return try await HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: predicate), options: options)
            .result(for: store)
    }

    private func category(_ type: HealthType, _ categoryType: HKCategoryType, _ aggregation: HealthAggregation,
                          windows: HealthWindows) async throws -> DataValue? {
        if aggregation == .latestValue {
            let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: categoryType)],
                                                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
            return try await query.result(for: store).first
                .flatMap { HealthKitNames.categoryValueText(typeID: type.id, value: $0.value) }.map(DataValue.text)
        }
        let range = windows.range(for: aggregation)
        // latestDate asks HealthKit for the newest entry that counts, however many ignored ones came after it.
        var predicates: [NSPredicate] = []
        if case .category(let countValues, let ignoreValues, _) = type.sample {
            if let countValues {
                predicates.append(NSPredicate(format: "%K IN %@", HKPredicateKeyPathCategoryValue, countValues))
            } else if !ignoreValues.isEmpty {
                predicates.append(NSPredicate(format: "NOT (%K IN %@)", HKPredicateKeyPathCategoryValue, ignoreValues))
            }
        }
        if aggregation != .latestDate {
            predicates.append(HKQuery.predicateForSamples(withStart: range.lowerBound, end: range.upperBound, options: []))
        }
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: categoryType, predicate: NSCompoundPredicate(andPredicateWithSubpredicates: predicates))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: aggregation == .latestDate ? 1 : nil)
        let entries = try await query.result(for: store).map { CategoryEntry(start: $0.startDate, end: $0.endDate, value: $0.value) }
        return HealthAggregates.category(type, aggregation, entries: entries, windows: windows)
    }

    // MARK: Sleep, workouts, activity, profile

    private func sleep(_ windows: HealthWindows) async -> [String: DataPoint] {
        let start = windows.calendar.date(byAdding: .day, value: -8, to: windows.todayStart) ?? windows.weekAgoStart
        let predicate = HKQuery.predicateForSamples(withStart: start, end: windows.now, options: [])
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        do {
            let samples = try await query.result(for: store).compactMap { sample in
                SleepSample.Stage(rawValue: sample.value).map { SleepSample(start: sample.startDate, end: sample.endDate, stage: $0) }
            }
            return HealthAggregates.sleep(samples, windows: windows)
        } catch {
            Logger.orbit.error("Reading sleep failed: \(error.localizedDescription)")
            Self.failed(family: "sleep")
            return [:]
        }
    }

    private func workouts(_ windows: HealthWindows) async -> [String: DataPoint] {
        let energy = HKQuantityType(.activeEnergyBurned)
        func activeEnergy(_ workout: HKWorkout) -> Double {
            workout.statistics(for: energy)?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
        }
        let distances = DataCatalog.healthTypes.filter { $0.id.hasPrefix("distance") }.compactMap { Self.sampleType(for: $0) as? HKQuantityType }
        func distance(_ workout: HKWorkout) -> Double? {
            distances.lazy.compactMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }.first
        }
        var points: [String: DataPoint] = [:]
        func set(_ field: WorkoutField, _ value: DataValue?, expiresAt: Date? = nil) {
            guard let value, let key = DataCatalog.key(for: .workout(field)) else { return }
            points[key] = DataPoint(value, updatedAt: windows.now, expiresAt: expiresAt, expiredValue: expiresAt.map { _ in .number(0) })
        }
        do {
            let latest = try await HKSampleQueryDescriptor(predicates: [.workout()], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
                                                           limit: 1).result(for: store).first
            let since = min(windows.calendarWeekStart, windows.todayStart)
            let recent = try await HKSampleQueryDescriptor(
                predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: windows.now, options: []))],
                sortDescriptors: []).result(for: store)
            let today = recent.filter { $0.startDate >= windows.todayStart }
            let week = recent.filter { $0.startDate >= windows.calendarWeekStart }
            let weekEnd = windows.calendar.date(byAdding: .weekOfYear, value: 1, to: windows.calendarWeekStart)
            set(.todayCount, .number(Double(today.count)), expiresAt: windows.tomorrowStart)
            set(.todayDuration, .number(today.map(\.duration).reduce(0, +)), expiresAt: windows.tomorrowStart)
            set(.weekCount, .number(Double(week.count)), expiresAt: weekEnd)
            set(.weekDuration, .number(week.map(\.duration).reduce(0, +)), expiresAt: weekEnd)
            set(.weekActiveEnergy, .number(week.map(activeEnergy).reduce(0, +)), expiresAt: weekEnd)
            if let latest {
                set(.lastType, .text(DataCatalog.workoutActivityNames[latest.workoutActivityType.rawValue] ?? "Training"))
                set(.lastStart, .date(latest.startDate))
                set(.lastEnd, .date(latest.endDate))
                set(.lastDuration, .number(latest.duration))
                set(.lastActiveEnergy, .number(activeEnergy(latest)))
                set(.lastDistance, distance(latest).map(DataValue.number))
            }
            return points
        } catch {
            Logger.orbit.error("Reading workouts failed: \(error.localizedDescription)")
            Self.failed(family: "workout")
            return [:]
        }
    }

    private func activity(_ windows: HealthWindows) async -> [String: DataPoint] {
        var components = windows.calendar.dateComponents([.era, .year, .month, .day], from: windows.now)
        components.calendar = windows.calendar
        let predicate = HKQuery.predicate(forActivitySummariesBetweenStart: components, end: components)
        do {
            guard let summary = try await HKActivitySummaryQueryDescriptor(predicate: predicate).result(for: store).first else { return [:] }
            let rings = ActivityRings(
                movesInTime: summary.activityMoveMode == .appleMoveTime,
                activeEnergy: summary.activeEnergyBurned.doubleValue(for: .kilocalorie()),
                activeEnergyGoal: summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie()),
                moveTime: summary.appleMoveTime.doubleValue(for: .second()),
                moveTimeGoal: summary.appleMoveTimeGoal.doubleValue(for: .second()),
                exerciseTime: summary.appleExerciseTime.doubleValue(for: .second()),
                exerciseGoal: summary.exerciseTimeGoal?.doubleValue(for: .second()) ?? 30 * 60,
                standHours: summary.appleStandHours.doubleValue(for: .count()),
                standGoal: summary.standHoursGoal?.doubleValue(for: .count()) ?? 12)
            return HealthAggregates.activity(rings, windows: windows)
        } catch {
            Logger.orbit.error("Reading Activity rings failed: \(error.localizedDescription)")
            Self.failed(family: "activity")
            return [:]
        }
    }

    private func stateOfMind(_ windows: HealthWindows) async -> [String: DataPoint] {
        func entry(_ mood: HKStateOfMind) -> MoodEntry {
            MoodEntry(date: mood.startDate, valence: mood.valence,
                      feeling: HealthKitNames.stateOfMindValenceClassification[mood.valenceClassification],
                      kind: HealthKitNames.stateOfMindKind[mood.kind],
                      labels: mood.labels.compactMap { HealthKitNames.stateOfMindLabel[$0] },
                      associations: mood.associations.compactMap { HealthKitNames.stateOfMindAssociation[$0] })
        }
        let range = windows.range(for: .count7d)
        do {
            let latest = try await HKSampleQueryDescriptor(predicates: [.stateOfMind()],
                                                           sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                                                           limit: 1).result(for: store).first
            let week = try await HKSampleQueryDescriptor(
                predicates: [.stateOfMind(HKQuery.predicateForSamples(withStart: range.lowerBound, end: range.upperBound, options: []))],
                sortDescriptors: []).result(for: store)
            return HealthAggregates.stateOfMind(latest: latest.map(entry), week: week.map(entry), windows: windows)
        } catch {
            Logger.orbit.error("Reading state of mind failed: \(error.localizedDescription)")
            Self.failed(family: "stateOfMind")
            return [:]
        }
    }

    private func assessments(_ windows: HealthWindows) async -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        func set(_ field: AssessmentField, _ value: DataValue?) {
            if let value, let key = DataCatalog.key(for: .assessment(field)) { points[key] = DataPoint(value, updatedAt: windows.now) }
        }
        for type in Self.assessmentTypes {
            do {
                let latest = try await HKSampleQueryDescriptor(predicates: [.sample(type: type)],
                                                               sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                                                               limit: 1).result(for: store).first
                if let gad7 = latest as? HKGAD7Assessment {
                    set(.gad7Score, .number(Double(gad7.score)))
                    set(.gad7Risk, HealthKitNames.gad7AssessmentRisk[gad7.risk].map(DataValue.text))
                    set(.gad7Date, .date(gad7.startDate))
                } else if let phq9 = latest as? HKPHQ9Assessment {
                    set(.phq9Score, .number(Double(phq9.score)))
                    set(.phq9Risk, HealthKitNames.phq9AssessmentRisk[phq9.risk].map(DataValue.text))
                    set(.phq9Date, .date(phq9.startDate))
                }
            } catch {
                Logger.orbit.error("Reading \(type.identifier) failed: \(error.localizedDescription)")
                Self.failed(family: "assessment")
            }
        }
        return points
    }

    /// The newest sample of `type`, or nil.
    private func latest(_ type: HKSampleType) async throws -> HKSample? {
        try await HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: nil)],
                                          sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                                          limit: 1).result(for: store).first
    }

    private func samples(_ type: HKSampleType, in range: Range<Date>) async throws -> [HKSample] {
        let predicate = HKQuery.predicateForSamples(withStart: range.lowerBound, end: range.upperBound, options: [])
        return try await HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: predicate)], sortDescriptors: [])
            .result(for: store)
    }

    private func electrocardiograms(_ windows: HealthWindows) async -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        func set(_ field: EcgField, _ value: DataValue?, expiresAt: Date? = nil) {
            if let value, let key = DataCatalog.key(for: .ecg(field)) {
                points[key] = DataPoint(value, updatedAt: windows.now, expiresAt: expiresAt)
            }
        }
        do {
            let type = HKObjectType.electrocardiogramType()
            if let ecg = try await latest(type) as? HKElectrocardiogram {
                set(.latestClassification, HealthKitNames.electrocardiogramClassification[ecg.classification].map(DataValue.text))
                set(.latestAverageHeartRate, ecg.averageHeartRate.map { .number($0.doubleValue(for: .count().unitDivided(by: .minute()))) })
                set(.latestSymptoms, HealthKitNames.electrocardiogramSymptomsStatus[ecg.symptomsStatus].map(DataValue.text))
                set(.latestDate, .date(ecg.startDate))
            }
            let week = try await samples(type, in: windows.range(for: .count7d))
            set(.count7d, .number(Double(week.count)), expiresAt: windows.tomorrowStart)
        } catch {
            Logger.orbit.error("Reading ECGs failed: \(error.localizedDescription)")
            Self.failed(family: "ecg")
        }
        return points
    }

    private func recordings(_ windows: HealthWindows) async -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        for (field, type) in [(RecordingsField.audiogramDate, HKObjectType.audiogramSampleType() as HKSampleType),
                              (.heartbeatSeriesDate, HKSeriesType.heartbeat())] {
            do {
                if let sample = try await latest(type), let key = DataCatalog.key(for: .recordings(field)) {
                    points[key] = DataPoint(.date(sample.startDate), updatedAt: windows.now)
                }
            } catch {
                Logger.orbit.error("Reading \(type.identifier) failed: \(error.localizedDescription)")
                Self.failed(family: "recordings")
            }
        }
        return points
    }

    /// Shared medications and their doses of today; nothing when none is shared.
    private func medications(_ windows: HealthWindows) async -> [String: DataPoint] {
        do {
            let medications = try await HKUserAnnotatedMedicationQueryDescriptor(predicate: nil, limit: nil).result(for: store)
            guard !medications.isEmpty else { return [:] }
            func name(_ medication: HKUserAnnotatedMedication) -> String {
                medication.nickname ?? medication.medication.displayText
            }
            let names = Dictionary(medications.map { ($0.medication.identifier, name($0)) }, uniquingKeysWith: { first, _ in first })
            func dose(_ event: HKMedicationDoseEvent) -> MedicationDose {
                MedicationDose(scheduledDate: event.scheduledDate, loggedAt: event.startDate,
                               name: names[event.medicationConceptIdentifier], scheduled: event.scheduleType == .schedule,
                               status: Self.doseStatus(event.logStatus))
            }
            let doseType = HKObjectType.medicationDoseEventType()
            let monthAgo = windows.calendar.date(byAdding: .day, value: -30, to: windows.todayStart) ?? windows.weekAgoStart
            let recent = try await samples(doseType, in: monthAgo..<windows.tomorrowStart).compactMap { $0 as? HKMedicationDoseEvent }.map(dose)
            return HealthAggregates.medications(active: medications.filter { !$0.isArchived }.map(name), doses: recent, windows: windows)
        } catch {
            Logger.orbit.error("Reading medications failed: \(error.localizedDescription)")
            Self.failed(family: "medication")
            return [:]
        }
    }

    private func visionPrescriptions(_ windows: HealthWindows) async -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        func set(_ field: VisionPrescriptionField, _ value: DataValue?) {
            if let value, let key = DataCatalog.key(for: .visionPrescription(field)) { points[key] = DataPoint(value, updatedAt: windows.now) }
        }
        do {
            guard let prescription = try await latest(HKObjectType.visionPrescriptionType()) as? HKVisionPrescription else { return [:] }
            set(.latestType, HealthKitNames.visionPrescriptionType[prescription.prescriptionType].map(DataValue.text))
            set(.latestIssued, .date(prescription.dateIssued))
            set(.latestExpires, prescription.expirationDate.map(DataValue.date))
        } catch {
            Logger.orbit.error("Reading vision prescriptions failed: \(error.localizedDescription)")
            Self.failed(family: "visionPrescription")
        }
        return points
    }

    private func characteristics(_ windows: HealthWindows) -> [String: DataPoint] {
        var points: [String: DataPoint] = [:]
        func set(_ field: CharacteristicField, _ value: DataValue?) {
            if let value, let key = DataCatalog.key(for: .characteristic(field)) { points[key] = DataPoint(value, updatedAt: windows.now) }
        }
        func text(_ field: CharacteristicField, _ raw: Int?) -> DataValue? {
            raw.flatMap { DataCatalog.characteristicValues[field]?[$0] }.map(DataValue.text)
        }
        let birth = (try? store.dateOfBirthComponents()).flatMap { windows.calendar.date(from: $0) }
        set(.dateOfBirth, birth.map(DataValue.date))
        set(.age, birth.flatMap { windows.calendar.dateComponents([.year], from: $0, to: windows.now).year }.map { .number(Double($0)) })
        set(.biologicalSex, text(.biologicalSex, (try? store.biologicalSex())?.biologicalSex.rawValue))
        set(.bloodType, text(.bloodType, (try? store.bloodType())?.bloodType.rawValue))
        set(.fitzpatrickSkinType, text(.fitzpatrickSkinType, (try? store.fitzpatrickSkinType())?.skinType.rawValue))
        set(.wheelchairUse, text(.wheelchairUse, (try? store.wheelchairUse())?.wheelchairUse.rawValue))
        set(.activityMoveMode, text(.activityMoveMode, (try? store.activityMoveMode())?.activityMoveMode.rawValue))
        return points
    }
}

/// The keys and families whose query failed during one `HealthReader.read`.
private final class FailedReads: @unchecked Sendable {
    var keys: Set<String> = []
    var families: Set<String> = []
}
