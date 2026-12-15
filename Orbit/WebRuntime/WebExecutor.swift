import Foundation

struct WebExecutor: Sendable {
    var caller: any ExecutorToolCalling
    var browser: any ExecutorBrowsing
    var approve: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision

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
