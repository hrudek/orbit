import Foundation

public enum DataDisplay: String, Hashable, Sendable {
    case count, decimal, percent, duration, distance, height, length, weight, energy, temperature, speed, water, swimDistance, depth, symbol
}

public struct DataBinding: Hashable, Sendable {
    public var key: String
    public var kind: DataKey.Kind
    public var display: DataDisplay?
    public var symbol: String?
    /// The text values are SF Symbol names, so a `symbol` component can show them as `{key}`.
    public var isSymbolName: Bool
    /// The text values are icon names from docs/icons/icons.json, so an `icon` component can show them as `{key}`.
    public var isIconName: Bool
    public var source: DataSource

    public init(key: String, kind: DataKey.Kind, display: DataDisplay?, symbol: String? = nil, isSymbolName: Bool = false,
                isIconName: Bool = false, source: DataSource) {
        self.key = key
        self.kind = kind
        self.display = display
        self.symbol = symbol
        self.isSymbolName = isSymbolName
        self.isIconName = isIconName
        self.source = source
    }
}

public enum DataSource: Hashable, Sendable {
    case clock
    case steps
    case health(HealthSource)
    case system(SystemDataKey.Source)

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

public struct HealthType: Hashable, Sendable {
    public enum Sample: Hashable, Sendable {
        case quantity(cumulative: Bool, unit: String)
        case category(countValues: [Int]?, ignoreValues: [Int], hasValueTexts: Bool)
    }

    public var id: String
    public var identifier: String
    public var title: String
    public var germanAlias: String?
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

    public func counts(categoryValue value: Int) -> Bool {
        guard case .category(let countValues, let ignoreValues, _) = sample else { return true }
        return countValues?.contains(value) ?? !ignoreValues.contains(value)
    }
}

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
    public var title: String
    public var germanAlias: String?
    public var noData: String?
}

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

    public static let symbolNameKeys = sourceKeys.filter(\.isSymbolName).map(\.key)
    public static let iconNameKeys = sourceKeys.filter(\.isIconName).map(\.key)

    public static func healthType(id: String) -> HealthType? {
        typesByID[id]
    }

    public static func key(for source: HealthSource) -> String? {
        keysBySource[source]
    }

    public static func healthSources(in keys: some Sequence<String>) -> [String: HealthSource] {
        var sources: [String: HealthSource] = [:]
        for key in keys {
            if case .health(let source) = binding(for: key)?.source { sources[key] = source }
        }
        return sources
    }

    public static func noDataText(for source: DataSource) -> String {
        if let noData = sourceTitles[source.name]?.noData { return noData }
        if case .health(.sample(let type, _)) = source { return "No data for “\(type.title)”" }
        return "No data for “\(sourceTitles[source.name]?.title ?? source.name)”"
    }

    public static var availableSummary: String {
        let titles = ["clock", "steps", "sleep", "workout", "activity", "characteristic", "stateOfMind", "assessment", "ecg",
                      "recordings", "medication", "visionPrescription", "calendar", "reminders", "contacts", "location",
                      "weather", "motion", "battery"].compactMap { sourceTitles[$0]?.title }
        return titles.joined(separator: ", ")
            + " and \(healthTypes.count) more Health data types such as heart rate, weight, nutrition and symptoms"
    }
}
