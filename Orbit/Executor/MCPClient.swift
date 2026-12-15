import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct ExecutorApproval: Equatable, Identifiable, Sendable {
    enum Decision: String, Sendable {
        case accept, decline, cancel
    }

    var requestID: String
    var message: String
    var approvalURL: URL?

    var id: String { requestID }
}

enum ExecutorToolResult: Equatable, Sendable {
    case value(JSONValue)
    case approvalRequired(ExecutorApproval)
}

protocol ExecutorToolCalling: Sendable {
    func call(_ path: String, input: JSONValue) async throws -> ExecutorToolResult
    func resume(_ approval: ExecutorApproval, decision: ExecutorApproval.Decision) async throws -> ExecutorToolResult
}

extension ExecutorToolCalling {
    func perform(_ path: String, input: JSONValue,
                 approve: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision) async throws -> JSONValue {
        var result = try await call(path, input: input)
        for _ in 0..<5 {
            guard case .approvalRequired(let approval) = result else { break }
            let decision = await approve(approval)
            result = try await resume(approval, decision: decision)
            if decision != .accept, case .approvalRequired = result { throw ExecutorError.approvalDeclined }
        }
        guard case .value(let value) = result else { throw ExecutorError.approvalDeclined }
        return value
    }
}

actor MCPSession {
    private let auth: any MCPAuthorizing
    private let http: any HTTPClient
    private let clientVersion: String
    private var session: (id: String?, endpoint: URL)?
    private var nextID = 1

    init(auth: any MCPAuthorizing, http: any HTTPClient, clientVersion: String) {
        self.auth = auth
        self.http = http
        self.clientVersion = clientVersion
    }

    func request(_ method: String, params: JSONValue) async throws -> JSONValue {
        let authorization = try await auth.authorization()
        do {
            try await initializeIfNeeded(authorization)
            return try await send(method, params: params, authorization: authorization) ?? .null
        } catch MCPSessionExpired.expired {
            session = nil
            try await initializeIfNeeded(authorization)
            return try await send(method, params: params, authorization: authorization) ?? .null
        }
    }

    func reset() {
        session = nil
    }

    private func initializeIfNeeded(_ authorization: MCPAuthorization) async throws {
        if let session, session.endpoint == authorization.endpoint { return }
        session = nil
        let params: JSONValue = [
            "protocolVersion": .string(ExecutorConfig.protocolVersion),
            "capabilities": [:],
            "clientInfo": ["name": "Orbit", "version": .string(clientVersion)],
        ]
        _ = try await send("initialize", params: params, authorization: authorization)
        _ = try await send("notifications/initialized", params: nil, authorization: authorization)
    }

    private func send(_ method: String, params: JSONValue?, authorization: MCPAuthorization) async throws -> JSONValue? {
        let isNotification = method.hasPrefix("notifications/")
        let id = nextID
        if !isNotification { nextID += 1 }
        var message: [String: JSONValue] = ["jsonrpc": "2.0", "method": .string(method)]
        if !isNotification { message["id"] = .int(id) }
        if let params { message["params"] = params }
        let body = try JSONValue.object(message).encoded()

        var token = authorization.token
        for attempt in 0..<2 {
            let request = MCPMessages.request(endpoint: authorization.endpoint, token: token, sessionID: session?.id,
                                              isInitialize: method == "initialize", body: body)
            let (data, response) = try await ExecutorHTTP.send(request, with: http)
            switch response.statusCode {
            case 401 where attempt == 0:
                token = try await auth.authorization(afterRejecting: token).token
                continue
            case 401:
                throw ExecutorError.unauthorized
            case 403:
                throw ExecutorError.forbidden
            case 404 where session?.id != nil && method != "initialize":
                throw MCPSessionExpired.expired
            case 202 where isNotification:
                return nil
            case 200..<300:
                if method == "initialize" {
                    session = (response.value(forHTTPHeaderField: "Mcp-Session-Id"), authorization.endpoint)
                }
                if isNotification { return nil }
                return try MCPMessages.result(for: id, data: data, response: response)
            default:
                throw ExecutorError.server(response.statusCode)
            }
        }
        throw ExecutorError.unauthorized
    }
}

private enum MCPSessionExpired: Error {
    case expired
}

enum MCPMessages {
    static func request(endpoint: URL, token: String, sessionID: String?, isInitialize: Bool, body: Data) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !isInitialize {
            request.setValue(ExecutorConfig.protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        }
        if let sessionID {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        request.httpBody = body
        return request
    }

    static func result(for id: Int, data: Data, response: HTTPURLResponse) throws -> JSONValue {
        let messages: [JSONValue]
        if ServerSentEvents.isEventStream(response) {
            messages = ServerSentEvents.parse(String(decoding: data, as: UTF8.self))
                .compactMap { try? JSONValue.decode(Data($0.data.utf8)) }
        } else {
            guard let json = try? JSONValue.decode(data) else { throw ExecutorError.unreadableResponse("no JSON") }
            messages = json.array ?? [json]
        }
        guard let reply = messages.first(where: { $0["id"]?.int == id && ($0["result"] != nil || $0["error"] != nil) }) else {
            throw ExecutorError.unreadableResponse("no reply to request \(id)")
        }
        if let error = reply["error"] {
            throw ExecutorError.toolFailed(error["message"]?.string ?? "MCP error \(error["code"]?.int ?? 0)")
        }
        return reply["result"] ?? .null
    }
}

struct ExecutorClient: ExecutorToolCalling, ExecutorBrowsing {
    var session: MCPSession

    func search(_ input: JSONValue) async throws -> JSONValue {
        try Self.plainResult(try await session.request("tools/call", params: ["name": "search", "arguments": input]))
    }

    func describe(_ paths: [String]) async throws -> JSONValue {
        let params: JSONValue = ["name": "describe", "arguments": ["paths": .array(paths.map(JSONValue.string))]]
        return try Self.plainResult(try await session.request("tools/call", params: params))
    }

    func call(_ path: String, input: JSONValue) async throws -> ExecutorToolResult {
        let result = try await session.request("tools/call", params: Self.callParams(path, input: input))
        return try Self.toolResult(from: result)
    }

    func resume(_ approval: ExecutorApproval, decision: ExecutorApproval.Decision) async throws -> ExecutorToolResult {
        let params: JSONValue = ["name": "resume", "arguments": [
            "requestId": .string(approval.requestID),
            "response": ["action": .string(decision.rawValue), "content": [:]],
        ]]
        return try Self.toolResult(from: try await session.request("tools/call", params: params))
    }

    static func callParams(_ path: String, input: JSONValue) -> JSONValue {
        ["name": "call", "arguments": ["calls": ["path": .string(path), "input": input]]]
    }

    static func toolResult(from result: JSONValue) throws -> ExecutorToolResult {
        let text = result["content"]?.array?.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined(separator: "\n") ?? ""
        let payload: JSONValue
        let parsed = try? JSONValue.decode(Data(text.utf8))
        for candidate in [result["structuredContent"], parsed] {
            if let candidate, candidate["status"]?.int != nil, candidate["code"]?.string != nil, let failure = ExecutorFailure.parse(candidate) {
                throw ExecutorError.failed(failure)
            }
        }
        if let structured = result["structuredContent"], structured["status"]?.string != nil {
            payload = structured
        } else if let parsed, parsed["status"]?.string != nil {
            payload = parsed
        } else if result["isError"]?.bool == true {
            throw failure(text: text.isEmpty ? "Executor rejected the call." : text)
        } else {
            throw ExecutorError.unreadableResponse("unknown result")
        }

        switch payload["status"]?.string {
        case "completed":
            guard let execution = payload["execution"] else { throw ExecutorError.unreadableResponse("without execution") }
            guard execution["ok"]?.bool != false else { throw failure(execution["error"]) }
            let outcome = execution["value"] ?? .null
            if outcome["path"] != nil, let ok = outcome["ok"]?.bool {
                guard ok else { throw failure(outcome["error"]) }
                return .value(outcome["value"] ?? .null)
            }
            return .value(outcome)
        case "approval-required", "input-required":
            guard let requestID = payload["requestId"]?.string else { throw ExecutorError.unreadableResponse("approval without requestId") }
            return .approvalRequired(ExecutorApproval(
                requestID: requestID,
                message: payload["elicitation"]?["message"]?.string ?? payload["message"]?.string ?? "Executor asks for approval.",
                approvalURL: (payload["approvalUrl"] ?? payload["elicitation"]?["url"])?.string.flatMap(URL.init(string:))))
        default:
            throw failure(payload["error"])
        }
    }

    static func failure(_ error: JSONValue?) -> ExecutorError {
        ExecutorFailure.parse(error).map(ExecutorError.failed) ?? .toolFailed(errorMessage(error))
    }

    static func failure(text: String) -> ExecutorError {
        ExecutorFailure.parse(text: text).map(ExecutorError.failed) ?? .toolFailed(text)
    }

    private static func errorMessage(_ error: JSONValue?) -> String {
        error?["response"]?["message"]?.string ?? error?["message"]?.string ?? error?.string ?? "The call in Executor failed."
    }

    static func plainResult(_ result: JSONValue) throws -> JSONValue {
        let text = result["content"]?.array?.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }
            .joined(separator: "\n") ?? ""
        if result["isError"]?.bool == true {
            throw failure(text: text.isEmpty ? "Executor rejected the request." : text)
        }
        if let structured = result["structuredContent"] { return structured }
        return (try? JSONValue.decode(Data(text.utf8))) ?? .string(text)
    }

    static func mcpToolValue(_ value: JSONValue) throws -> JSONValue {
        if value["isError"]?.bool == true {
            let text = value["content"]?.array?.compactMap { $0["text"]?.string }.joined(separator: "\n")
            throw ExecutorError.toolFailed(text?.isEmpty == false ? text! : "T3 Code reported an error.")
        }
        return value["structuredContent"] ?? value
    }
}
