import Foundation

public enum HealthAccessState: Equatable, Sendable {
    case unavailable
    case notRequested
    case requested
}

public enum HealthNotice: Equatable, Sendable {
    case request
    case noData([String])
    case shareRecords(records: [String], noData: [String])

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
