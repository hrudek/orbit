import Foundation
import Testing

/// Envelopes as Executor sends them (captured live 2026-12-15, recovery text shortened).
enum ExecutorEnvelopes {
    static let recovery: JSONValue = ["action": "Do not automatically repeat this call or duplicate its change.",
                                      "instructions": "Tell the user what is known."]

    /// `call` with one path: the tool's failure inside a completed execution.
    static func callFailure(_ path: String, code: String, status: Int, message: String, retryable: Bool = false) -> JSONValue {
        ["structuredContent": ["status": "completed", "execution": ["ok": true, "value": [
            "path": .string(path), "ok": false,
            "error": [
                "kind": "ToolFailure",
                "message": .string("\(code) (HTTP \(status)): \(message) Recovery: Do not automatically repeat this call. Retryable (unchanged call): no."),
                "response": ["code": .string(code), "status": .int(status), "message": .string(message), "recovery": recovery,
                             "retryable": .bool(retryable), "phase": "call", "reference": "442dc040e2ef177abe4ce6fba85e2643"],
            ],
        ]]]]
    }

    /// The text a program sees when a management tool throws: "Error: " and the JSON.
    static func thrownText(code: String, status: Int, message: String, reason: String? = nil) throws -> String {
        var json: [String: JSONValue] = ["code": .string(code), "status": .int(status), "message": .string(message),
                                         "recovery": recovery, "retryable": false, "phase": "call"]
        if let reason { json["reason"] = .string(reason) }
        return "Error: " + String(decoding: try JSONValue.object(json).encoded(), as: UTF8.self)
    }
}

struct ExecutorFailureTests {
    private func thrown(_ result: JSONValue) -> ExecutorError? {
        do {
            _ = try ExecutorClient.toolResult(from: result)
            return nil
        } catch {
            return error as? ExecutorError
        }
    }

    private func failure(_ result: JSONValue) -> ExecutorFailure? {
        guard case .failed(let failure)? = thrown(result) else { return nil }
        return failure
    }

    @Test func appNameTakenFromACallEnvelope() throws {
        let message = "An app with this name already exists. Choose another name, or deploy to the existing app by its ID."
        let failure = try #require(failure(ExecutorEnvelopes.callFailure(
            "tools.executor.appManagement.create", code: "AppNameTaken", status: 409, message: message)))
        #expect(failure == ExecutorFailure(status: 409, code: "AppNameTaken", message: message, retryable: false))
        #expect(failure.kind == .nameTaken)
        #expect(ExecutorError.failed(failure).errorDescription == message)
    }

    @Test func sourceConflictWithAndWithoutReason() throws {
        let message = "The app's source changed since it was read. Read the latest source, reapply the change, then commit against the new revision."
        let live = try #require(failure(ExecutorEnvelopes.callFailure(
            "tools.executor.appManagement.commit", code: "SourceError", status: 409, message: message)))
        #expect(live.kind == .sourceConflict)

        let text = try ExecutorEnvelopes.thrownText(code: "SourceError", status: 409, message: message, reason: "conflict")
        let tagged = try #require(failure(["isError": true, "content": [["type": "text", "text": .string(text)]]]))
        #expect(tagged.reason == "conflict")
        #expect(tagged.kind == .sourceConflict)

        let other = try #require(ExecutorFailure.parse(text: try ExecutorEnvelopes.thrownText(
            code: "SourceError", status: 400, message: "Paths must be valid Unicode.", reason: "invalid-path")))
        #expect(other.kind == .source)
        #expect(other.message == "Paths must be valid Unicode.")
    }

    @Test func versionChangedFromThrownText() throws {
        let message = "The app's active version changed. Read the latest source and reconcile changes before retrying."
        let text = try ExecutorEnvelopes.thrownText(code: "AppVersionChanged", status: 409, message: message)
        // As `execute` reports it: the execution failed with the thrown text.
        let result: JSONValue = ["structuredContent": ["status": "completed", "execution": ["ok": false, "error": .string(text)]]]
        let failure = try #require(failure(result))
        #expect(failure.kind == .versionChanged)
        #expect(failure.status == 409)
        #expect(failure.message == message)
    }

    @Test func headlineTextWithoutResponseObject() throws {
        let failure = try #require(failure(["structuredContent": ["status": "completed", "execution": ["ok": true, "value": [
            "path": "tools.executor.apps.source", "ok": false,
            "error": ["kind": "ToolFailure", "message": "OrganizationForbidden (HTTP 403): Your role does not allow this. Recovery: Ask an admin. Phase: call."],
        ]]]]))
        #expect(failure == ExecutorFailure(status: 403, code: "OrganizationForbidden", message: "Your role does not allow this."))
        #expect(failure.kind == .other)
    }

    @Test func transientServerAndNetworkFailures() throws {
        let unavailable = try #require(failure(ExecutorEnvelopes.callFailure(
            "tools.executor.apps.source", code: "UpstreamUnavailable", status: 503, message: "Executor is restarting.", retryable: true)))
        #expect(unavailable.kind == .transient)
        #expect(TransientFailure.isTransient(ExecutorError.failed(unavailable)))

        let gateway = ExecutorFailure(status: 504, code: "GatewayTimeout", message: "Timed out")
        #expect(gateway.kind == .transient)
        // An app's own tool throwing is reported as 502 but is not an outage.
        let thrown = ExecutorFailure(status: 502, code: "ToolCallFailed", message: "Invalid manifest")
        #expect(thrown.kind == .other)

        #expect(TransientFailure.isTransient(ExecutorError.server(502)))
        #expect(TransientFailure.isTransient(ExecutorError.network("The network connection was lost.")))
    }

    @Test func approvalPauseIsAResultNotAFailure() throws {
        let paused: JSONValue = ["structuredContent": [
            "status": "approval-required", "requestId": "req-9",
            "elicitation": ["message": "App löschen?", "requestedSchema": [:]],
        ]]
        let approval = ExecutorApproval(requestID: "req-9", message: "App löschen?")
        #expect(try ExecutorClient.toolResult(from: paused) == .approvalRequired(approval))
        let failure = ExecutorFailure.approvalRequired(approval)
        #expect(failure.kind == .approvalRequired)
        #expect(failure.approval == approval)
        #expect(failure.status == nil)
    }

    @Test func bareErrorJSONIsAFailureNotAnEnvelope() throws {
        let json = #"{"code":"SourceError","status":409,"message":"The app's source changed since it was read.","retryable":false}"#
        let expected = ExecutorFailure(status: 409, code: "SourceError", message: "The app's source changed since it was read.", retryable: false)
        #expect(failure(["content": [["type": "text", "text": .string(json)]]]) == expected)
        #expect(failure(["structuredContent": try JSONValue.decode(Data(json.utf8))]) == expected)
    }

    @Test func retryableFalseIsNeverRetried() {
        for failure in [ExecutorFailure(status: 503, code: "ServiceUnavailable", message: "Service temporarily unavailable", retryable: false),
                        ExecutorFailure(status: 502, code: "ToolCallFailed", message: "Tool call timed out", retryable: false)] {
            #expect(!failure.isTransient)
            #expect(!TransientFailure.isTransient(ExecutorError.failed(failure)))
        }
        #expect(ExecutorFailure(status: 400, code: "Busy", message: "x", retryable: true).isTransient)
    }

    @Test func unstructuredFailuresStayPlainMessages() {
        #expect(thrown(["isError": true, "content": [["type": "text", "text": "App not reachable"]]]) == .toolFailed("App not reachable"))
        #expect(thrown(["isError": true, "content": [["type": "text", "text": "Error: {not json"]]]) == .toolFailed("Error: {not json"))
        #expect(ExecutorFailure.parse(text: "Error: {\"message\":\"no code\"}") == nil)
        #expect(ExecutorFailure.parse(text: "Bad thing (HTTP 409): not a code") == nil)
    }
}
