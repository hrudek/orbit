import Observation
import WatchConnectivity

@MainActor
@Observable
final class WatchStatus: NSObject, WCSessionDelegate {
    enum State {
        case checking
        case unsupported
        case notPaired
        case appMissing
        case connected
    }

    private(set) var state = State.checking

    func start() {
        guard WCSession.isSupported() else {
            state = .unsupported
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    nonisolated private static func state(of session: WCSession) -> State {
        guard session.activationState == .activated else { return .unsupported }
        if !session.isPaired { return .notPaired }
        return session.isWatchAppInstalled ? .connected : .appMissing
    }

    nonisolated private func update(from session: WCSession) {
        let state = Self.state(of: session)
        Task { @MainActor in self.state = state }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        update(from: session)
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        update(from: session)
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// iOS deactivates the session when the user switches watches; the next one needs a new activation.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
