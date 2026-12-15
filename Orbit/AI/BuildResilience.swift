import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Errors a build waits out instead of failing: the network dropped (often because iOS suspended Orbit), a request
/// timed out, or a server answered 5xx.
enum TransientFailure {
    private static let urlCodes: Set<URLError.Code> = [
        .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
        .dnsLookupFailed, .internationalRoamingOff, .callIsActive, .dataNotAllowed, .cannotLoadFromNetwork,
        .backgroundSessionWasDisconnected, .secureConnectionFailed,
    ]
    /// ECONNRESET, ECONNABORTED ("Software caused connection abort", typical after suspension), ENOTCONN, ETIMEDOUT.
    private static let posixCodes: Set<Int> = [53, 54, 57, 60]
    /// Executor tool errors that name a timeout or an unreachable service.
    private static let toolHints = ["timeout", "timed out", "temporarily", "unavailable", "econnreset", "socket hang up",
                                    "network"]
    /// Gateway statuses, as whole words only: "revision 503" or an id with these digits is no outage.
    private static let toolStatuses: Set<Substring> = ["502", "503", "504"]

    static func isTransient(_ error: any Error) -> Bool {
        switch error {
        case let error as URLError: return urlCodes.contains(error.code)
        case let error as ExecutorError:
            switch error {
            case .network: return true
            case .server(let status): return status >= 500 || status == 408 || status == 429
            case .failed(let failure) where failure.retryable != nil || failure.isTransient: return failure.isTransient
            case .toolFailed, .failed:
                let lower = (error.toolMessage ?? "").lowercased()
                return toolHints.contains { lower.contains($0) }
                    || lower.split { !$0.isLetter && !$0.isNumber }.contains(where: toolStatuses.contains)
            default: return false
            }
        case let error as AIError:
            switch error {
            case .network, .server, .overloaded, .rateLimited: return true
            default: return false
            }
        default:
            let error = error as NSError
            return error.domain == NSPOSIXErrorDomain && posixCodes.contains(error.code)
        }
    }

    /// 5 s, 10 s, 20 s … at most 2 min.
    static func backoff(after failures: Int) -> Duration {
        .seconds(min(5 * (1 << min(max(failures - 1, 0), 5)), 120))
    }
}

/// A build that was still running when Orbit last saved, so a relaunch picks it up: an agent build polls its
/// thread again, an Orbit build waits as "Paused" and starts over when Orbit is active.
struct BuildRecord: Codable, Equatable, Sendable {
    var id: UUID
    var instruction: String
    var original: MiniAppManifest?
    var title: String
    var route: BuildRoute
    /// The agent's thread or session, once launched.
    var agentTask: AgentTask?
    var startedAt: Date
    /// The deployment of `original` the edit started from.
    var baseVersion: OrbitEditBase?
    /// nil in records saved before it existed: the build id.
    var launchID: UUID?

    private enum CodingKeys: String, CodingKey {
        case id, instruction, original, title, route, startedAt, baseVersion, launchID
        case agentTask = "t3Task"
    }
}

protocol BuildStoring {
    func load() -> [BuildRecord]
    func save(_ records: [BuildRecord])
}

/// `builds.json` in Application Support.
struct BuildFileStore: BuildStoring {
    var url: URL

    static var standard: BuildFileStore {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return BuildFileStore(url: folder.appendingPathComponent("builds.json"))
    }

    func load() -> [BuildRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([BuildRecord].self, from: data)) ?? []
    }

    func save(_ records: [BuildRecord]) {
        if records.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(records).write(to: url, options: .atomic)
    }
}

/// A running build's hold on background time; the app backs it with `BGContinuedProcessingTask` or
/// `beginBackgroundTask`.
struct BuildBackgroundWork {
    /// 0…1 and the step's title, for the system's progress UI.
    var progress: @MainActor (Double, String) -> Void = { _, _ in }
    /// Ends the hold; success false when the build paused or failed.
    var end: @MainActor (Bool) -> Void = { _ in }
}
