import Foundation
import HealthKit
import Observation
import os

@MainActor
@Observable
final class HealthAccess {
    typealias State = HealthAccessState

    private(set) var state: State = HealthReader.isAvailable ? .notRequested : .unavailable
    private(set) var readKeys: Set<String> = []
    private(set) var recordsRequested = UserDefaults.standard.bool(forKey: HealthAccess.recordsRequestedKey)
    private static let recordsRequestedKey = "health.recordsRequested"
    var publish: ([String: DataPoint], Set<String>) -> Void = { _, _ in }
    /// The apps whose Health queries to read, and where their inputs go.
    var apps: () -> [MiniAppManifest] = { [] }
    var publishQueries: (HealthQueryInputs) -> Void = { _ in }

    @ObservationIgnored private let reader = HealthReader()
    @ObservationIgnored private var observed: Set<HKSampleType> = []
    @ObservationIgnored private var observedKeys: Set<String> = []

    func updateState() async {
        guard state != .unavailable else { return }
        state = await reader.authorizationRequested() ? .requested : .notRequested
    }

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

    func requestRecordAccess(thenRead keys: Set<String>) async {
        guard state != .unavailable else { return }
        await reader.requestPerObjectAuthorization()
        recordsRequested = true
        UserDefaults.standard.set(true, forKey: Self.recordsRequestedKey)
        await refresh(keys)
    }

    func refresh(_ keys: Set<String>) async {
        guard state == .requested || recordsRequested else { return }
        let sources = DataCatalog.healthSources(in: keys)
        if !sources.isEmpty {
            let read = await reader.read(sources)
            readKeys.formUnion(sources.keys)
            publish(read.points, read.answered(Set(sources.keys)))
        }
        let queries = queryRequest()
        if !queries.isEmpty { publishQueries(await reader.queryInputs(for: queries)) }
    }

    private func queryRequest() -> HealthQueryRequest {
        HealthQueryRequest(apps(), at: .now, calendar: .autoupdatingCurrent)
    }

    func observe(_ keys: Set<String>) {
        guard state == .requested || recordsRequested else { return }
        observedKeys.formUnion(keys)
        let types = HealthReader.sampleTypes(for: Array(DataCatalog.healthSources(in: keys).values))
            .union(HealthReader.sampleTypes(for: queryRequest())).subtracting(observed)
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

private struct ObserverDone: @unchecked Sendable {
    let call: () -> Void

    init(_ call: @escaping () -> Void) {
        self.call = call
    }
}
