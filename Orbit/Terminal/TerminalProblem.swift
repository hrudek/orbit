import Foundation

/// Why a machine shows no terminal, and the one step that helps.
struct TerminalProblem: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        case retry
        /// Check the login or let the key in.
        case setUp
        case forgetKey
    }

    var title: String
    var advice: String
    var step: Step
    /// A changed host key: the one trusted so far and the one offered now.
    var keys: (known: SSHHostKey, offered: SSHHostKey)?

    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.advice == b.advice && a.step == b.step && a.keys?.known == b.keys?.known
            && a.keys?.offered == b.keys?.offered
    }

    init(_ error: any Error, machine: TerminalMachine, hasNetwork: Bool = true) {
        step = .retry
        switch error {
        case _ where !hasNetwork:
            title = "This iPhone is offline"
            advice = "Connect to Wi-Fi or mobile data, then try again."
        case SSHError.unreachable, SSHError.timedOut:
            title = "\(machine.address) does not answer"
            advice = "Check that Tailscale is on, on this iPhone and on the machine, and that the machine is awake."
        case SSHError.loginRejected:
            title = "The login was rejected"
            advice = "\(machine.address) does not accept this iPhone’s key for “\(machine.user)”. Add the key there or check the user name."
            step = .setUp
        case SSHError.hostKeyRejected:
            title = "Not connected"
            advice = "You did not accept the fingerprint, so nothing was sent to \(machine.address)."
        case SSHError.hostKeyChanged(let known, let offered):
            title = "This may be another machine"
            advice = """
            \(machine.address) shows a different key than before. That is normal after a new installation. Otherwise someone may be \
            intercepting the connection. Orbit does not connect.
            """
            step = .forgetKey
            keys = (known, offered)
        case SSHError.requestRefused:
            title = "No terminal on this machine"
            advice = "The login works, but \(machine.address) refuses to open a shell."
        case SSHError.closed, RexError.offline, RexError.interrupted:
            title = "The connection dropped"
            advice = "Try again."
        case let error as RexError:
            title = "Rex has a problem"
            advice = error.localizedDescription
        default:
            title = "No connection"
            advice = error.localizedDescription
        }
    }
}
