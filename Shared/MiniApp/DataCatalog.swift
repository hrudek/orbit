import Foundation

/// How `{key:unit}` shows a number. Values are stored in one fixed unit per key: meters, seconds,
/// kilograms, kilocalories, degrees Celsius, milliliters, meters per second, fractions for percent.
public enum DataDisplay: String, Hashable, Sendable {
    case count, decimal, percent, duration, distance, height, length, weight, energy, temperature, speed, water, swimDistance, depth, symbol
}

/// One data key a manifest may read: what kind of value it holds and which provider fills it in.
public struct DataBinding: Hashable, Sendable {
    public var key: String
    public var kind: DataKey.Kind
    public var display: DataDisplay?
    /// The unit symbol for `display == .symbol`.
    public var symbol: String?
    public var source: DataSource

    public init(key: String, kind: DataKey.Kind, display: DataDisplay?, symbol: String? = nil, source: DataSource) {
        self.key = key
        self.kind = kind
        self.display = display
        self.symbol = symbol
        self.source = source
    }
}

/// Who provides a key. A new framework (calendar, weather, …) adds a case here, its keys to
/// `docs/data-bindings.json` and a provider in the app.
public enum DataSource: Hashable, Sendable {
    /// `date.now`: the moment the view is drawn.
    case clock
    /// `health.steps.*`: the app's step counter (HealthKit and CoreMotion).
    case steps
    case health(HealthSource)
    /// Calendar, reminders, contacts, location, weather, motion and battery (`Orbit/SystemData`).
    case system(SystemDataKey.Source)

    /// Identifies the source in `DataCatalog.sourceTitles`.
    public var name: String {
        switch self {
        case .clock: "clock"
        case .steps: "steps"
        case .health(let health): health.name
        case .system(let system): system.rawValue
        }
    }
}

public enum HealthSource: Hashable, Sendable {
    case sample(HealthType, HealthAggregation)
    case sleep(SleepField)
    case workout(WorkoutField)
    case activity(ActivityField)
    case characteristic(CharacteristicField)
    case stateOfMind(StateOfMindField)
    case assessment(AssessmentField)
    case ecg(EcgField)
    case recordings(RecordingsField)
    case medication(MedicationField)
    case visionPrescription(VisionPrescriptionField)

    public var name: String {
        switch self {
        case .sample(let type, _): type.id
        case .sleep: "sleep"
        case .workout: "workout"
        case .activity: "activity"
        case .characteristic: "characteristic"
        case .stateOfMind: "stateOfMind"
        case .assessment: "assessment"
        case .ecg: "ecg"
        case .recordings: "recordings"
        case .medication: "medication"
        case .visionPrescription: "visionPrescription"
        }
    }
}

/// A HealthKit quantity or category type, read with the generic `health.<id>.<aggregation>` keys.
public struct HealthType: Hashable, Sendable {
    public enum Sample: Hashable, Sendable {
        /// `unit` is the HealthKit unit string values are read in.
        case quantity(cumulative: Bool, unit: String)
        /// Counts only entries with one of `countValues` when given, never those with `ignoreValues`.
        /// `hasValueTexts`: the values have German texts, read with `latestValue`.
        case category(countValues: [Int]?, ignoreValues: [Int], hasValueTexts: Bool)
    }

    public var id: String
    /// The HealthKit identifier, e.g. `HKQuantityTypeIdentifierStepCount`.
    public var identifier: String
    /// German name, shown when the type has no data.
    public var title: String
    public var sample: Sample
    public var display: DataDisplay
    public var symbol: String?

    public var aggregations: [AggregationSpec] {
        switch sample {
        case .quantity(cumulative: true, _): DataCatalog.cumulativeAggregations
        case .quantity(cumulative: false, _): DataCatalog.discreteAggregations
        case .category(_, _, let hasValueTexts):
            DataCatalog.categoryAggregations + (hasValueTexts ? DataCatalog.categoryValueAggregations : [])
        }
    }

    /// Whether a category entry with this value counts.
    public func counts(categoryValue value: Int) -> Bool {
        guard case .category(let countValues, let ignoreValues, _) = sample else { return true }
        return countValues?.contains(value) ?? !ignoreValues.contains(value)
    }
}

/// One aggregation suffix of a type class; `display` nil means the type's own display.
public struct AggregationSpec: Hashable, Sendable {
    public var aggregation: HealthAggregation
    public var kind: DataKey.Kind
    public var display: DataDisplay?

    init(_ aggregation: HealthAggregation, kind: DataKey.Kind, display: DataDisplay?) {
        self.aggregation = aggregation
        self.kind = kind
        self.display = display
    }
}

public struct SourceTitle: Hashable, Sendable {
    /// German name of the source.
    public var title: String
    /// German "no data" text, e.g. "Keine Schlafdaten".
    public var noData: String?
}

/// Every data key a manifest may reference. Generated parts come from `docs/data-bindings.json`.
public enum DataCatalog {
    private static let fixed = Dictionary(uniqueKeysWithValues: sourceKeys.map { ($0.key, $0) })
    private static let typesByID = Dictionary(uniqueKeysWithValues: healthTypes.map { ($0.id, $0) })
    private static let keysBySource = Dictionary(uniqueKeysWithValues: sourceKeys.compactMap { binding -> (HealthSource, String)? in
        if case .health(let source) = binding.source { (source, binding.key) } else { nil }
    })

    public static func binding(for key: String) -> DataBinding? {
        if let binding = fixed[key] { return binding }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "health", let type = typesByID[String(parts[1])],
              let spec = type.aggregations.first(where: { $0.aggregation.rawValue == parts[2] }) else { return nil }
        let display = spec.kind == .number ? spec.display ?? type.display : nil
        return DataBinding(key: key, kind: spec.kind, display: display, symbol: display == .symbol ? type.symbol : nil,
                           source: .health(.sample(type, spec.aggregation)))
    }

    public static func healthType(id: String) -> HealthType? {
        typesByID[id]
    }

    /// The fixed key a source fills in, e.g. `health.sleep.asleep` for `.sleep(.asleep)`.
    public static func key(for source: HealthSource) -> String? {
        keysBySource[source]
    }

    /// The keys among `keys` that `HealthReader` reads, with their sources; the step counter's keys are not among them.
    public static func healthSources(in keys: some Sequence<String>) -> [String: HealthSource] {
        var sources: [String: HealthSource] = [:]
        for key in keys {
            if case .health(let source) = binding(for: key)?.source { sources[key] = source }
        }
        return sources
    }

    /// German "no data" text for a source, e.g. "Keine Schlafdaten" or "Keine Daten für „Ruhepuls“".
    public static func noDataText(for source: DataSource) -> String {
        if let noData = sourceTitles[source.name]?.noData { return noData }
        if case .health(.sample(let type, _)) = source { return "Keine Daten für „\(type.title)“" }
        return "Keine Daten für „\(sourceTitles[source.name]?.title ?? source.name)“"
    }

    /// German list of what mini-apps can show, for explanations.
    public static var availableSummary: String {
        let titles = ["clock", "steps", "sleep", "workout", "activity", "characteristic", "stateOfMind", "assessment", "ecg",
                      "recordings", "medication", "visionPrescription", "calendar", "reminders", "contacts", "location",
                      "weather", "motion", "battery"].compactMap { sourceTitles[$0]?.title }
        return titles.joined(separator: ", ")
            + " und \(healthTypes.count) weitere Health-Datentypen wie Herzfrequenz, Gewicht, Ernährung und Symptome"
    }
}
