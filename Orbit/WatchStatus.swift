import Observation
import os
import WatchConnectivity

/// The paired watch's state, and the channel that sends it the mini-apps and the latest values.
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
    /// Mini-apps that did not fit into what WatchConnectivity carries; the watch does not show them.
    private(set) var leftOut: [String] = []
    /// The newest payload the watch has not received yet; sent once the session is active and the app installed.
    @ObservationIgnored private var pending: WatchPayload?

    func start() {
        guard WCSession.isSupported() else {
            state = .unsupported
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ payload: WatchPayload) {
        let trimmed = payload.trimmed()
        pending = trimmed.payload
        leftOut = trimmed.leftOut
        flush()
    }

    private func flush() {
        guard state == .connected, let payload = pending else { return }
        do {
            try WCSession.default.updateApplicationContext(payload.context())
            pending = nil
        } catch {
            Logger.orbit.error("Sending mini-apps to the watch failed: \(error.localizedDescription)")
        }
    }

    nonisolated private static func state(of session: WCSession) -> State {
        guard session.activationState == .activated else { return .unsupported }
        if !session.isPaired { return .notPaired }
        return session.isWatchAppInstalled ? .connected : .appMissing
    }

    nonisolated private func update(from session: WCSession) {
        let state = Self.state(of: session)
        Task { @MainActor in
            self.state = state
            self.flush()
        }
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
