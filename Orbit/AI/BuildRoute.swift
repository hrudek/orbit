import Foundation

enum BuildRoute: String, Codable, Equatable, Sendable {
    case orbit
    case agent = "t3"
}

enum BuildStatusText {
    static func failure(step: BuildState, error: any Error) -> String {
        let what = switch step {
        case .writing: "Writing the app"
        case .validating: "Checking the app"
        case .dataAccess: "Checking data access"
        case .adding: "Saving the app"
        default: "The build"
        }
        return "\(what) failed: \(message(for: error))"
    }

    static func message(for error: any Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        return "Couldn't build the app: \(error.localizedDescription)"
    }

    static func threadStatus(_ status: String) -> String {
        switch status {
        case "preparing", "queued", "starting": "Starting"
        case "running": "Working"
        case "waiting": "Waiting for an answer"
        case "idle", "completed": "Checking for the app…"
        case "interrupted": "Interrupted"
        case "failed": "Failed"
        case "cancelled": "Cancelled"
        default: status
        }
    }
}
