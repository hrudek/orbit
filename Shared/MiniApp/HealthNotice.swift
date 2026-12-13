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

    public static func notice(for manifest: MiniAppManifest, state: HealthAccessState, readKeys: Set<String>,
                              context: DataContext) -> HealthNotice? {
        let bindings = manifest.dataBindings.compactMap(DataCatalog.binding(for:))
        let usesHealth = bindings.contains {
            if case .clock = $0.source { false } else { true }
        }
        guard usesHealth else { return nil }
        switch state {
        case .unavailable: return nil
        case .notRequested: return .request
        case .requested:
            var texts: [String] = []
            for binding in bindings where readKeys.contains(binding.key) && context.value(for: binding.key) == nil {
                let text = DataCatalog.noDataText(for: binding.source)
                if !texts.contains(text) { texts.append(text) }
            }
            return texts.isEmpty ? nil : .noData(texts)
        }
    }
}
