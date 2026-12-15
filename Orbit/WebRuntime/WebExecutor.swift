import Foundation

/// Executor as a page reaches it through `orbit.executor`: app tools, search and describe, with approval
/// pauses answered by the user in Orbit.
struct WebExecutor: Sendable {
    var caller: any ExecutorToolCalling
    var browser: any ExecutorBrowsing
    var approve: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision

    /// Runs one tool and returns its plain value. Any answer but accept to an approval pause throws
    /// `ExecutorError.approvalDeclined`, whatever Executor replies to the decline.
    func call(_ path: String, input: JSONValue) async throws -> JSONValue {
        var result = try await caller.call(path, input: input)
        for _ in 0..<5 {
            guard case .approvalRequired(let approval) = result else { break }
            let decision = await approve(approval)
            guard decision == .accept else {
                _ = try? await caller.resume(approval, decision: decision)
                throw ExecutorError.approvalDeclined
            }
            result = try await caller.resume(approval, decision: .accept)
        }
        guard case .value(let value) = result else { throw ExecutorError.approvalDeclined }
        return value
    }

    func search(_ input: JSONValue) async throws -> JSONValue {
        try await browser.search(input)
    }

    func describe(_ paths: [String]) async throws -> JSONValue {
        try await browser.describe(paths)
    }
}
