import Network
import Observation

/// Whether the iPhone has any network, to tell that apart from a machine that does not answer.
@MainActor
@Observable
final class NetworkState {
    static let shared = NetworkState()

    private(set) var isOnline = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status != .unsatisfied
            Task { @MainActor in NetworkState.shared.isOnline = online }
        }
        monitor.start(queue: .main)
    }
}
