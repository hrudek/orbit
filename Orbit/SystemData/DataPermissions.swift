import Foundation
import Observation

@MainActor
@Observable
final class DataPermissions {
    private(set) var access: [Permission: DataAccess] = [:]
    private(set) var isRequesting = false
    @ObservationIgnored private let readers: any SystemDataReading

    init(readers: any SystemDataReading) {
        self.readers = readers
    }

    func refresh() async {
        for source in Permission.allCases.sorted(by: { _, other in other == .health }) {
            access[source] = await readers.access(source)
        }
    }

    nonisolated static func permission(for key: String) -> Permission? {
        switch DataCatalog.binding(for: key)?.source {
        case .steps, .health: .health
        case .system(let source):
            switch source {
            case .calendar, .upcoming, .shifts: .calendar
            case .reminders: .reminders
            case .contacts: .contacts
            case .location, .weather: .location
            case .motion: .motion
            case .battery, .queries, .appCalendars: nil
            }
        case .clock, nil: nil
        }
    }

    var requestable: [Permission] {
        Permission.allCases.filter { access[$0]?.canRequest ?? true }
    }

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
