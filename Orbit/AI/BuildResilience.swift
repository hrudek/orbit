import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum TransientFailure {
    private static let urlCodes: Set<URLError.Code> = [
        .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
        .dnsLookupFailed, .internationalRoamingOff, .callIsActive, .dataNotAllowed, .cannotLoadFromNetwork,
        .backgroundSessionWasDisconnected, .secureConnectionFailed,
    ]
    private static let posixCodes: Set<Int> = [53, 54, 57, 60]
    private static let toolHints = ["timeout", "timed out", "temporarily", "unavailable", "econnreset", "socket hang up",
                                    "network"]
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

    static func backoff(after failures: Int) -> Duration {
        .seconds(min(5 * (1 << min(max(failures - 1, 0), 5)), 120))
    }
}

struct BuildRecord: Codable, Equatable, Sendable {
    var id: UUID
    var instruction: String
    var original: MiniAppManifest?
    var title: String
    var route: BuildRoute
    var agentTask: AgentTask?
    var startedAt: Date
    var baseVersion: OrbitEditBase?
    var launchID: UUID?
    var agentChoice: AgentChoice?
    var asksForAgent: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, instruction, original, title, route, startedAt, baseVersion, launchID, agentChoice, asksForAgent
        case agentTask = "t3Task"
    }
}

protocol BuildStoring {
    func load() -> [BuildRecord]
    func save(_ records: [BuildRecord])
}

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

struct BuildBackgroundWork {
    var progress: @MainActor (Double, String) -> Void = { _, _ in }
    var end: @MainActor (Bool) -> Void = { _ in }
}
