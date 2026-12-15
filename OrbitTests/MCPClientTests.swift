import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

struct FixedAuth: MCPAuthorizing {
    var token = "T1"
    var refreshed = "T2"

    func authorization() async throws -> MCPAuthorization { MCPAuthorization(token: token, endpoint: ExecutorConfig.mcpURL) }
    func authorization(afterRejecting token: String) async throws -> MCPAuthorization {
        guard token == self.token else { throw ExecutorError.unauthorized }
        return MCPAuthorization(token: refreshed, endpoint: ExecutorConfig.mcpURL)
    }
}

/// A fake Executor: records `call` paths and inputs and answers from a script.
final class FakeExecutor: ExecutorToolCalling, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [ExecutorToolResult]
    private(set) var calls: [(path: String, input: JSONValue)] = []
    private(set) var resumed: [(String, ExecutorApproval.Decision)] = []
    /// Runs before every call, e.g. to hold it at a `Gate`.
    var beforeCall: (@Sendable () async -> Void)?
    /// Tool paths that always fail, without using up a result.
    var failures: [String: ExecutorError] = [:]

    init(_ results: [ExecutorToolResult]) {
        self.results = results
    }

    func call(_ path: String, input: JSONValue) async throws -> ExecutorToolResult {
        await beforeCall?()
        return try lock.withLock {
            calls.append((path, input))
            if let failure = failures[path] { throw failure }
            guard !results.isEmpty else { throw ExecutorError.server(500) }
            return results.removeFirst()
        }
    }

    func resume(_ approval: ExecutorApproval, decision: ExecutorApproval.Decision) async throws -> ExecutorToolResult {
        try lock.withLock {
            resumed.append((approval.requestID, decision))
            guard !results.isEmpty else { throw ExecutorError.server(500) }
            return results.removeFirst()
        }
    }
}

/// Suspends callers until it is opened; for ordering tests without sleeping.
actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

enum MCPFixtures {
    static func rpc(_ id: Int, result: JSONValue) -> String {
        String(decoding: try! JSONValue.object(["jsonrpc": "2.0", "id": .int(id), "result": result]).encoded(), as: UTF8.self)
    }

    /// The MCP result of Executor's `call` tool around a tool's value.
    static func callResult(_ path: String, value: JSONValue) -> JSONValue {
        let payload: JSONValue = ["status": "completed", "execution": ["ok": true, "value": ["path": .string(path), "ok": true, "value": value]]]
        return ["content": [["type": "text", "text": .string(String(decoding: try! payload.encoded(), as: UTF8.self))]]]
    }

    static func message(_ request: URLRequest) -> JSONValue {
        (try? JSONValue.decode(request.httpBody ?? Data())) ?? .null
    }
}

struct MCPSessionTests {
    @Test func initializesKeepsTheSessionAndReadsSSEReplies() async throws {
        let http = ScriptedHTTP { request, _ in
            let message = MCPFixtures.message(request)
            switch message["method"]?.string {
            case "initialize":
                return (200, ["Content-Type": "application/json", "Mcp-Session-Id": "S-1"],
                        MCPFixtures.rpc(message["id"]!.int!, result: ["protocolVersion": "2025-06-18", "capabilities": [:]]))
            case "notifications/initialized":
                return (202, [:], "")
            default:
                let id = message["id"]!.int!
                let sse = ": ping\n\nevent: message\ndata: {\"jsonrpc\":\"2.0\",\"method\":\"notifications/progress\",\"params\":{}}\n\n"
                    + "event: message\ndata: \(MCPFixtures.rpc(id, result: ["ok": true]))\n\n"
                return (200, ["Content-Type": "text/event-stream"], sse)
            }
        }
        let session = MCPSession(auth: FixedAuth(), http: http, clientVersion: "1.0")
        #expect(try await session.request("tools/call", params: ["name": "call"]) == ["ok": true])
        #expect(try await session.request("tools/call", params: ["name": "call"]) == ["ok": true])

        let methods = http.requests.map { MCPFixtures.message($0)["method"]?.string }
        #expect(methods == ["initialize", "notifications/initialized", "tools/call", "tools/call"])
        let initialize = http.requests[0]
        #expect(initialize.url == ExecutorConfig.mcpURL)
        #expect(initialize.value(forHTTPHeaderField: "Authorization") == "Bearer T1")
        #expect(initialize.value(forHTTPHeaderField: "Accept") == "application/json, text/event-stream")
        #expect(initialize.value(forHTTPHeaderField: "Mcp-Session-Id") == nil)
        #expect(MCPFixtures.message(initialize)["params"]?["protocolVersion"] == "2025-06-18")
        #expect(MCPFixtures.message(initialize)["params"]?["clientInfo"]?["name"] == "Orbit")
        for request in http.requests.dropFirst() {
            #expect(request.value(forHTTPHeaderField: "Mcp-Session-Id") == "S-1")
            #expect(request.value(forHTTPHeaderField: "MCP-Protocol-Version") == "2025-06-18")
        }
        #expect(MCPFixtures.message(http.requests[1])["id"] == nil)
    }

    @Test func restartsAnExpiredSessionAndRefreshesARejectedToken() async throws {
        let http = ScriptedHTTP { request, index in
            let message = MCPFixtures.message(request)
            let id = message["id"]?.int ?? 0
            switch (index, message["method"]?.string) {
            case (_, "initialize"): return (200, ["Mcp-Session-Id": "S-\(index)"], MCPFixtures.rpc(id, result: [:]))
            case (_, "notifications/initialized"): return (202, [:], "")
            case (2, _): return (404, [:], "")
            case (5, _): return (401, [:], "")
            default: return (200, [:], MCPFixtures.rpc(id, result: ["n": .int(index)]))
            }
        }
        let session = MCPSession(auth: FixedAuth(), http: http, clientVersion: "1.0")
        #expect(try await session.request("tools/call", params: [:]) == ["n": 6])
        #expect(http.requests[5].value(forHTTPHeaderField: "Mcp-Session-Id") == "S-3")
        #expect(http.requests[6].value(forHTTPHeaderField: "Authorization") == "Bearer T2")
    }

    @Test func mapsHTTPAndJSONRPCErrors() async throws {
        let forbidden = MCPSession(auth: FixedAuth(), http: ScriptedHTTP { _, _ in (403, [:], "") }, clientVersion: "1")
        await #expect(throws: ExecutorError.forbidden) { try await forbidden.request("tools/call", params: [:]) }
        let rejected = MCPSession(auth: FixedAuth(token: "T1", refreshed: "T1"),
                                  http: ScriptedHTTP { _, _ in (401, [:], "") }, clientVersion: "1")
        await #expect(throws: ExecutorError.unauthorized) { try await rejected.request("tools/call", params: [:]) }

        let response = HTTPURLResponse(url: ExecutorConfig.mcpURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
        #expect(throws: ExecutorError.toolFailed("Unknown tool")) {
            try MCPMessages.result(for: 3, data: Data(#"{"jsonrpc":"2.0","id":3,"error":{"code":-32602,"message":"Unknown tool"}}"#.utf8),
                                   response: response)
        }
        #expect(throws: ExecutorError.self) { try MCPMessages.result(for: 3, data: Data("<html>".utf8), response: response) }
    }
}

struct ExecutorClientTests {
    @Test func wrapsToolCallsInExecutorsCallTool() {
        #expect(ExecutorClient.callParams("tools.orbit.miniapps.changes", input: ["sinceRevision": 2]) == [
            "name": "call", "arguments": ["calls": ["path": "tools.orbit.miniapps.changes", "input": ["sinceRevision": 2]]],
        ])
    }

    @Test func readsCompletedFailedAndPausedResults() throws {
        let completed = MCPFixtures.callResult("tools.orbit.miniapps.changes", value: ["revision": 3, "changes": []])
        #expect(try ExecutorClient.toolResult(from: completed) == .value(["revision": 3, "changes": []]))

        let failed: JSONValue = ["structuredContent": ["status": "completed", "execution": ["ok": true, "value": [
            "path": "tools.orbit.miniapps.put", "ok": false,
            "error": ["kind": "ToolFailure", "response": ["code": "ToolCallFailed", "status": 502, "message": "Invalid mini-app manifest"]],
        ]]]]
        #expect(throws: ExecutorError.failed(ExecutorFailure(status: 502, code: "ToolCallFailed", message: "Invalid mini-app manifest"))) {
            try ExecutorClient.toolResult(from: failed)
        }

        let paused: JSONValue = ["structuredContent": [
            "status": "approval-required", "requestId": "req-1",
            "elicitation": ["message": "T3-Code-Thread starten?", "requestedSchema": [:]],
            "approvalUrl": "https://app.executor.sh/approve/req-1",
        ]]
        #expect(try ExecutorClient.toolResult(from: paused) == .approvalRequired(ExecutorApproval(
            requestID: "req-1", message: "T3-Code-Thread starten?", approvalURL: URL(string: "https://app.executor.sh/approve/req-1"))))

        #expect(throws: ExecutorError.toolFailed("App not reachable")) {
            try ExecutorClient.toolResult(from: ["isError": true, "content": [["type": "text", "text": "App not reachable"]]])
        }
    }

    @Test func performAsksForApprovalAndResumes() async throws {
        let approval = ExecutorApproval(requestID: "req-1", message: "OK?")
        let executor = FakeExecutor([.approvalRequired(approval), .value(["threadId": "t"])])
        let value = try await executor.perform("p", input: [:]) { _ in .accept }
        #expect(value == ["threadId": "t"])
        #expect(executor.calls.count == 1)
        #expect(executor.resumed.map(\.0) == ["req-1"])
        #expect(executor.resumed.map(\.1) == [.accept])

        let declined = FakeExecutor([.approvalRequired(approval), .approvalRequired(approval)])
        await #expect(throws: ExecutorError.approvalDeclined) { try await declined.perform("p", input: [:]) { _ in .decline } }
    }

    @Test func aRejectedPutKeepsTheConflictCode() throws {
        let rejected: JSONValue = ["status": "completed", "execution": ["ok": true, "value": [
            "path": "tools.orbit.miniapps.put", "ok": false,
            "error": ["kind": "ToolFailure", "message": "ToolCallFailed (HTTP 502): …",
                      "response": ["code": "ToolCallFailed", "status": 502,
                                   "message": "The app threw Error: MINIAPP_CONFLICT: \"wasser\" is at revision 7, not baseRevision 3."]],
        ]]]
        let text = String(decoding: try rejected.encoded(), as: UTF8.self)
        let message = "The app threw Error: MINIAPP_CONFLICT: \"wasser\" is at revision 7, not baseRevision 3."
        #expect(throws: ExecutorError.failed(ExecutorFailure(status: 502, code: "ToolCallFailed", message: message))) {
            try ExecutorClient.toolResult(from: ["content": [["type": "text", "text": .string(text)]]])
        }
        #expect(ExecutorError.failed(ExecutorFailure(status: 502, code: "ToolCallFailed", message: message)).toolMessage == message)
    }

    @Test func t3ToolErrorsBecomeMessages() throws {
        #expect(try ExecutorClient.mcpToolValue(["structuredContent": ["threadId": "t"]]) == ["threadId": "t"])
        #expect(throws: ExecutorError.toolFailed("project not found")) {
            try ExecutorClient.mcpToolValue(["isError": true, "content": [["type": "text", "text": "project not found"]]])
        }
    }
}
