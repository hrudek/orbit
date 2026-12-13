import Foundation
import HealthKit
import Observation
import os

/// Health access for mini-apps: one request for every type, reading the keys the stored mini-apps
/// use, and observers that wake the app when their data changes.
@MainActor
@Observable
final class HealthAccess {
    typealias State = HealthAccessState

    private(set) var state: State = HealthReader.isAvailable ? .notRequested : .unavailable
    /// Keys read at least once since launch; only these can be reported as having no data.
    private(set) var readKeys: Set<String> = []
    /// Whether "Medikamente & Sehhilfen freigeben" was tapped on this device. iOS never tells which
    /// medications and prescriptions were shared.
    private(set) var recordsRequested = UserDefaults.standard.bool(forKey: HealthAccess.recordsRequestedKey)
    private static let recordsRequestedKey = "health.recordsRequested"
    var publish: ([String: DataPoint]) -> Void = { _ in }

    @ObservationIgnored private let reader = HealthReader()
    @ObservationIgnored private var observed: Set<HKSampleType> = []
    @ObservationIgnored private var observedKeys: Set<String> = []

    func updateState() async {
        guard state != .unavailable else { return }
        state = await reader.authorizationRequested() ? .requested : .notRequested
    }

    /// "Alle Health-Daten freigeben": iOS shows its own sheet once per new type.
    func requestAccess(thenRead keys: Set<String>) async {
        guard state != .unavailable else { return }
        do {
            try await reader.requestAuthorization()
        } catch {
            Logger.orbit.error("HealthKit authorization failed: \(error.localizedDescription)")
        }
        await updateState()
        await refresh(keys)
    }

    /// "Medikamente & Sehhilfen freigeben": iOS shows a sheet per type where the owner picks what to share.
    func requestRecordAccess(thenRead keys: Set<String>) async {
        guard state != .unavailable else { return }
        do {
            try await reader.requestPerObjectAuthorization()
        } catch {
            Logger.orbit.error("HealthKit per-object authorization failed: \(error.localizedDescription)")
        }
        recordsRequested = true
        UserDefaults.standard.set(true, forKey: Self.recordsRequestedKey)
        await refresh(keys)
    }

    /// Reads `keys`. Before the Health step only medications and prescriptions can have data.
    func refresh(_ keys: Set<String>) async {
        guard state == .requested || recordsRequested else { return }
        let sources = DataCatalog.healthSources(in: keys)
        guard !sources.isEmpty else { return }
        let points = await reader.points(for: sources)
        readKeys.formUnion(sources.keys)
        publish(points)
    }

    /// Registers observers with hourly background delivery for the types behind `keys`, once per type.
    func observe(_ keys: Set<String>) {
        guard state == .requested || recordsRequested else { return }
        observedKeys.formUnion(keys)
        let types = HealthReader.sampleTypes(for: Array(DataCatalog.healthSources(in: keys).values)).subtracting(observed)
        for type in types {
            observed.insert(type)
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                let done = ObserverDone(completion)
                guard error == nil else {
                    done.call()
                    return
                }
                let access = self
                Task { @MainActor in
                    if let access { await access.refresh(access.observedKeys) }
                    done.call()
                }
            }
            reader.store.execute(query)
            let identifier = type.identifier
            reader.store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, error in
                if let error {
                    Logger.orbit.error("HealthKit background delivery is off for \(identifier): \(error.localizedDescription)")
                }
            }
        }
    }
}

/// HealthKit's observer completion handler is not marked Sendable but may be called from any thread.
private struct ObserverDone: @unchecked Sendable {
    let call: () -> Void

    init(_ call: @escaping () -> Void) {
        self.call = call
    }
}
