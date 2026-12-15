import Foundation

/// The "Connected tools" section of a web app's prompt: the Executor tools that match the request, found once when
/// the app is generated, so the page calls real paths with real input names instead of guessing them.
/// Only the request text goes to Executor's `search`; no tool is called.
enum ConnectedTools {
    static let maxTools = 6
    /// The whole section, heading included, stays below this many UTF-8 bytes.
    static let byteCap = 3_072
    static let timeout: Duration = .seconds(4)
    static let maxQueryLength = 200
    static let maxDescriptionLength = 140
    static let maxInputLength = 320

    static let heading = "# Connected tools (Executor, found for this request)"
    static let fallbackHint = "The page finds its tools at run time with orbit.executor.search and describe, as above."

    /// Searches Executor for `instruction` and formats the matches; `browser` nil means Orbit is not connected.
    static func section(for instruction: String, browser: (any ExecutorBrowsing)?, timeout: Duration = timeout) async -> String {
        guard let browser else {
            return "\(heading)\nOrbit has no Executor connection right now. \(fallbackHint)"
        }
        let query = String(instruction.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxQueryLength))
        let input: JSONValue = ["query": .string(query), "limit": .int(maxTools * 2)]
        guard let result = await firstResult(within: timeout, { try await browser.search(input) }) else {
            return "\(heading)\nExecutor search failed or took too long. \(fallbackHint)"
        }
        return section(fromSearch: result)
    }

    /// The section for one `search` answer: `{items: [{path, description, input}], namespaces: [{path, router?}]}`.
    static func section(fromSearch result: JSONValue) -> String {
        let routers = (result["namespaces"]?.array ?? []).compactMap { $0["router"] != nil ? $0["path"]?.string : nil }
        // Executor's own tools manage apps and accounts; a page has no use for them.
        let items = (result["items"]?.array ?? []).filter { item in
            guard let path = item["path"]?.string else { return false }
            return path.hasPrefix("tools") && !path.hasPrefix("tools.executor.")
        }
        // An app's own tools before the raw API routers beneath it: their inputs are short and made for this.
        let ranked = items.filter { !isRouted($0, under: routers) } + items.filter { isRouted($0, under: routers) }
        guard !ranked.isEmpty else {
            return """
            \(heading)
            Executor has no tool matching this request. If neither orbit.data nor a public API covers the data, \
            report it as missing data (report_missing_data) instead of building the page.
            """
        }
        var text = """
        \(heading)
        Orbit searched the owner's Executor for this request. For a service listed here, call exactly this path with \
        exactly these input names through orbit.executor.call({path, input}); no search or describe needed for it. If \
        nothing listed fits and neither orbit.data nor a public API covers the data, report it as missing data \
        (report_missing_data) instead of building the page.
        """
        var count = 0
        for item in ranked where count < maxTools {
            let entry = "\n" + line(for: item)
            guard text.utf8.count + entry.utf8.count <= byteCap else { break }
            text += entry
            count += 1
        }
        return text
    }

    static func line(for item: JSONValue) -> String {
        let path = item["path"]?.string ?? ""
        var line = "- \(path)"
        if let description = item["description"]?.string.map(oneLine), !description.isEmpty {
            line += ": " + truncated(description, to: maxDescriptionLength)
        }
        if let input = item["input"]?.string.map(compactInput), !input.isEmpty {
            line += "\n  input: " + truncated(input, to: maxInputLength)
        }
        return line
    }

    /// One line, without the `[key: string]: unknown` catch-alls Executor adds to every object type; an object with
    /// nothing else becomes `object`.
    static func compactInput(_ input: String) -> String {
        oneLine(input)
            .replacingOccurrences(of: " & { [key: string]: unknown }", with: "")
            .replacingOccurrences(of: "{ [key: string]: unknown }", with: "object")
            .replacingOccurrences(of: ", [key: string]: unknown", with: "")
    }

    private static func isRouted(_ item: JSONValue, under routers: [String]) -> Bool {
        guard let path = item["path"]?.string else { return false }
        return routers.contains { path.hasPrefix($0 + ".") }
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func truncated(_ text: String, to length: Int) -> String {
        text.count <= length ? text : String(text.prefix(length - 1)) + "…"
    }

    /// `work`'s value, or nil when it fails or takes longer than `timeout`. Returns at the deadline even when
    /// `work` ignores cancellation; whichever finishes first cancels the other.
    static func firstResult<T: Sendable>(within timeout: Duration,
                                         _ work: @escaping @Sendable () async throws -> T) async -> T? {
        let race = Race<T?>()
        return await withCheckedContinuation { continuation in
            race.start(continuation, tasks: [
                Task { race.finish(try? await work()) },
                Task {
                    try? await Task.sleep(for: timeout)
                    race.finish(nil)
                },
            ])
        }
    }
}

/// Resumes a continuation with the first value only and then cancels the racing tasks.
private final class Race<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var tasks: [Task<Void, Never>] = []
    private var result: T?

    func start(_ continuation: CheckedContinuation<T, Never>, tasks: [Task<Void, Never>]) {
        let finished: T? = lock.withLock {
            self.tasks = tasks
            if result == nil { self.continuation = continuation }
            return result
        }
        guard let finished else { return }
        tasks.forEach { $0.cancel() }
        continuation.resume(returning: finished)
    }

    func finish(_ value: T) {
        let ready: (CheckedContinuation<T, Never>?, [Task<Void, Never>])? = lock.withLock {
            guard result == nil else { return nil }
            result = value
            return (continuation, tasks)
        }
        guard let (continuation, tasks) = ready, let continuation else { return }
        tasks.forEach { $0.cancel() }
        continuation.resume(returning: value)
    }
}
