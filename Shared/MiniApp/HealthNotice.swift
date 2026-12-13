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
    /// Medications or vision prescriptions had no data: iOS shares them only through its per-object
    /// sheet ("Medikamente & Sehhilfen freigeben"). Lists every source without data.
    case shareRecords([String])

    public static func notice(for manifest: MiniAppManifest, state: HealthAccessState, readKeys: Set<String>,
                              context: DataContext) -> HealthNotice? {
        let bindings = manifest.dataBindings.compactMap(DataCatalog.binding(for:)).filter {
            if case .health = $0.source { true } else { $0.source == .steps }
        }
        guard !bindings.isEmpty, state != .unavailable else { return nil }
        let usesSharedTypes = bindings.contains { !DataCatalog.perObjectSources.contains($0.source.name) }
        if usesSharedTypes && state == .notRequested { return .request }
        var texts: [String] = []
        var missingRecords = false
        for binding in bindings where readKeys.contains(binding.key) && context.value(for: binding.key) == nil {
            missingRecords = missingRecords || DataCatalog.perObjectSources.contains(binding.source.name)
            let text = DataCatalog.noDataText(for: binding.source)
            if !texts.contains(text) { texts.append(text) }
        }
        if texts.isEmpty { return nil }
        return missingRecords ? .shareRecords(texts) : .noData(texts)
    }
}
