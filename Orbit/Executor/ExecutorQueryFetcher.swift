import Foundation

/// Fetches the results of the apps' executor queries when they are due and keeps them in the App Group, where the
/// widgets read them.
@MainActor
final class ExecutorQueryFetcher {
    private let store: ExecutorQueryStore
    private let caller: @MainActor () -> (any ExecutorToolCalling)?
    private let timeout: Duration
    private let clock: () -> Date
    private(set) var results: [String: ExecutorQueryResult]
    private var running = false

    init(store: ExecutorQueryStore = .shared, timeout: Duration = .seconds(20), clock: @escaping () -> Date = { .now },
         caller: @escaping @MainActor () -> (any ExecutorToolCalling)?) {
        self.store = store
        self.caller = caller
        self.timeout = timeout
        self.clock = clock
        results = store.load()
    }

    /// The queries to fetch now: one per cache key, those whose last attempt is older than their refresh interval.
    func due(_ apps: [MiniAppManifest], at now: Date) -> [ExecutorQuery] {
        var due: [String: ExecutorQuery] = [:]
        for query in apps.flatMap({ $0.parsedQueries(ExecutorQuery.self) }) {
            let key = query.cacheKey
            if let earlier = due[key], earlier.refreshMinutes <= query.refreshMinutes { continue }
            due[key] = query
        }
        return due.values.filter { query in
            results[query.cacheKey].map { now.timeIntervalSince($0.attempted) >= Double(query.refreshMinutes) * 60 } ?? true
        }
        .sorted { $0.cacheKey < $1.cacheKey }
    }

    /// Fetches the due queries; whether a result changed. Results no app asks for any more are dropped.
    func fetch(_ apps: [MiniAppManifest]) async -> Bool {
        guard !running else { return false }
        running = true
        defer { running = false }
        let now = clock()
        let due = due(apps, at: now)
        let outcomes = await outcomes(of: due, timeout: timeout)
        guard !Task.isCancelled else { return false }
        let keys = Set(apps.flatMap { $0.parsedQueries(ExecutorQuery.self) }.map(\.cacheKey))
        return save(merging(outcomes, of: due, startedAt: now).filter { keys.contains($0.key) })
    }

    /// Fetches all queries of one app, due or not; whether a result changed. A failure does not count as an attempt,
    /// so the next regular fetch, which waits longer, still comes when it is due.
    func fetchNow(_ app: MiniAppManifest, timeout: Duration) async -> Bool {
        let now = clock()
        let queries = app.parsedQueries(ExecutorQuery.self)
        let outcomes = await outcomes(of: queries, timeout: timeout)
        return save(merging(outcomes, of: queries, startedAt: now, failuresCount: false))
    }

    private func outcomes(of queries: [ExecutorQuery], timeout: Duration) async -> [String: Outcome] {
        guard !queries.isEmpty else { return [:] }
        let caller = caller()
        let byKey = Dictionary(queries.map { ($0.cacheKey, $0) }) { first, _ in first }
        return await withTaskGroup(of: (String, Outcome).self) { group in
            for (key, query) in byKey {
                group.addTask { (key, await Self.fetch(query, with: caller, timeout: timeout)) }
            }
            var outcomes: [String: Outcome] = [:]
            for await (key, outcome) in group { outcomes[key] = outcome }
            return outcomes
        }
    }

    /// The results with these outcomes, except where a fetch that started later has already answered.
    private func merging(_ outcomes: [String: Outcome], of queries: [ExecutorQuery], startedAt now: Date,
                         failuresCount: Bool = true) -> [String: ExecutorQueryResult] {
        var next = results
        for query in queries {
            let earlier = results[query.cacheKey] ?? ExecutorQueryResult(updated: nil)
            guard let outcome = outcomes[query.cacheKey], earlier.attempted <= now else { continue }
            let attempted = failuresCount ? now : earlier.attempted
            next[query.cacheKey] = switch outcome {
            case .value(let value): query.extract(value, at: now)
            case .failed(let message): earlier.failed(message, at: attempted)
            case .paused(let message): earlier.failed(message, at: attempted, clear: true)
            }
        }
        return next
    }

    private func save(_ next: [String: ExecutorQueryResult]) -> Bool {
        guard next != results else { return false }
        results = next
        do {
            try store.save(next)
        } catch {
            OrbitLog(source: .app, category: "executor").error("Saving the executor query results failed: \(error)")
        }
        return true
    }

    enum Outcome: Sendable {
        case value(QueryValue)
        case failed(String)
        /// Executor asks for approval or input, which a widget cannot give.
        case paused(String)
    }

    nonisolated static func fetch(_ query: ExecutorQuery, with caller: (any ExecutorToolCalling)?, timeout: Duration) async -> Outcome {
        guard let caller else { return .failed("Orbit is not connected to Executor") }
        do {
            let input = query.input.json
            let result = try await withExecutorTimeout(timeout) { try await caller.call(query.path, input: input) }
            switch result {
            case .value(let value):
                return try .value(QueryValue(json: mcpUnwrapped(value)))
            case .approvalRequired(let approval):
                _ = try? await withExecutorTimeout(timeout) { try await caller.resume(approval, decision: .cancel) }
                return .paused("Executor asks for approval before running \(query.path); a widget cannot give it, so allow the tool without approval in Executor")
            }
        } catch ExecutorChatError.timedOut {
            return .failed("Executor did not answer in time")
        } catch {
            return .failed(ExecutorService.message(for: error))
        }
    }
}

extension ExecutorQueryFetcher {
    /// What a tool of an MCP-backed app returns: its `structuredContent`, else the JSON in its text content (such
    /// as GitHub's MCP tools give it), else that text. Any other value as it is.
    nonisolated static func mcpUnwrapped(_ value: JSONValue) throws -> JSONValue {
        guard case .object(let fields) = value, let content = fields["content"]?.array,
              Set(fields.keys).isSubset(of: ["content", "structuredContent", "isError", "_meta"]) else { return value }
        let text = content.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined(separator: "\n")
        if fields["isError"]?.bool == true { throw ExecutorError.toolFailed(text.isEmpty ? "The tool reported an error." : text) }
        if let structured = fields["structuredContent"] { return structured }
        return (try? JSONValue.decode(Data(text.utf8))) ?? .string(text)
    }
}

extension QueryValue {
    init(json: JSONValue) {
        switch json {
        case .null: self = .null
        case .bool(let value): self = .bool(value)
        case .int(let value): self = .number(Double(value))
        case .double(let value): self = .number(value)
        case .string(let value): self = .text(value)
        case .array(let items): self = .list(items.map(QueryValue.init(json:)))
        case .object(let fields): self = .object(fields.mapValues(QueryValue.init(json:)))
        }
    }

    var json: JSONValue {
        switch self {
        case .null: .null
        case .bool(let value): .bool(value)
        case .number(let value): value.rounded() == value && abs(value) < 1e15 ? .int(Int(value)) : .double(value)
        case .text(let value): .string(value)
        case .list(let items): .array(items.map(\.json))
        case .object(let fields): .object(fields.mapValues(\.json))
        }
    }
}
