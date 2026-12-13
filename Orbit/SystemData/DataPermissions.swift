import Foundation
import Observation

/// What iOS currently allows per data source, and the "Alles erlauben" walk through every dialog.
@MainActor
@Observable
final class DataPermissions {
    private(set) var access: [Permission: DataAccess] = [:]
    private(set) var isRequesting = false
    @ObservationIgnored private let readers: any SystemDataReading

    init(readers: any SystemDataReading) {
        self.readers = readers
    }

    /// Health is asked last: HealthKit answers asynchronously, the other frameworks at once.
    func refresh() async {
        for source in Permission.allCases.sorted(by: { _, other in other == .health }) {
            access[source] = await readers.access(source)
        }
    }

    /// Sources iOS will still show a dialog for (unknown ones count, until `refresh` ran).
    var requestable: [Permission] {
        Permission.allCases.filter { access[$0]?.canRequest ?? true }
    }

    /// Sources Orbit can read from.
    var readable: [Permission] {
        Permission.allCases.filter { access[$0]?.allowsReading ?? false }
    }

    func request(_ sources: [Permission]) async {
        guard !isRequesting else { return }
        isRequesting = true
        for source in sources {
            await readers.request(source)
        }
        await refresh()
        isRequesting = false
    }

    func requestAll() async {
        await refresh()
        await request(requestable)
    }
}
