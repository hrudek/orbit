import Foundation

/// Whether the app asked for Health access. iOS never tells whether reading was allowed.
public enum HealthAccessState: Equatable, Sendable {
    case unavailable
    case notRequested
    case requested
}

/// What a mini-app screen says about its Health data.
public enum HealthNotice: Equatable, Sendable {
    /// Access was never asked for.
    case request
    /// Read, but these sources had no data: "Keine Schlafdaten".
    case noData([String])
    /// Medications or vision prescriptions were not shared yet or had no data: iOS shares them only
    /// through its per-object sheet ("Medikamente & Sehhilfen freigeben"). `noData` lists the other
    /// sources without data, which need the Health settings instead.
    case shareRecords(records: [String], noData: [String])

    /// `recordsRequested`: whether "Medikamente & Sehhilfen freigeben" was tapped on this device.
    public static func notice(for manifest: MiniAppManifest, state: HealthAccessState, recordsRequested: Bool,
                              readKeys: Set<String>, context: DataContext) -> HealthNotice? {
        let bindings = manifest.dataBindings.compactMap(DataCatalog.binding(for:)).filter {
            if case .health = $0.source { true } else { $0.source == .steps }
        }
        guard !bindings.isEmpty, state != .unavailable else { return nil }
        let isRecord = { (binding: DataBinding) in DataCatalog.perObjectSources.contains(binding.source.name) }
        let records = bindings.filter(isRecord)
        let others = bindings.filter { !isRecord($0) }
        if !others.isEmpty && state == .notRequested { return .request }
        func texts(_ bindings: [DataBinding]) -> [String] {
            var texts: [String] = []
            for binding in bindings {
                let text = DataCatalog.noDataText(for: binding.source)
                if !texts.contains(text) { texts.append(text) }
            }
            return texts
        }
        func missing(_ bindings: [DataBinding]) -> [DataBinding] {
            bindings.filter { readKeys.contains($0.key) && context.value(for: $0.key) == nil }
        }
        let recordTexts = texts(recordsRequested ? missing(records) : records)
        let noData = texts(missing(others))
        if !recordTexts.isEmpty { return .shareRecords(records: recordTexts, noData: noData) }
        return noData.isEmpty ? nil : .noData(noData)
    }
}
