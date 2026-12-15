import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum ExecutorError: Error, Equatable, LocalizedError {
    case notConnected
    case signInCancelled
    case signInFailed(String)
    case unauthorized
    case forbidden
    case network(String)
    case server(Int)
    case unreadableResponse(String)
    case unsupportedSourceEntry(String)
    case toolFailed(String)
    case failed(ExecutorFailure)
    case approvalDeclined
    case agentNotLinked(CodingAgent)

    var errorDescription: String? {
        switch self {
        case .notConnected: "Orbit isn’t connected to Executor."
        case .signInCancelled: "Sign-in was cancelled."
        case .signInFailed(let reason): "Signing in to Executor failed: \(reason)"
        case .unauthorized: "Executor rejected the sign-in (401). Connect Orbit again."
        case .forbidden: "Executor denied access to the organization (403)."
        case .network(let message): "Can’t reach Executor: \(message)"
        case .server(let status): "Executor reported an error (\(status))."
        case .unreadableResponse(let detail): "Couldn’t read Executor’s response (\(detail))."
        case .unsupportedSourceEntry(let path): "\(path) is not a text file."
        case .toolFailed(let message): message
        case .failed(let failure): failure.message
        case .approvalDeclined: "The approval was declined."
        case .agentNotLinked(let agent): "Executor has no \(agent.title) account for Orbit. Link \(agent.title) in Executor, then tap Test connection."
        }
    }
}

extension ExecutorError {
    var failure: ExecutorFailure? {
        if case .failed(let failure) = self { failure } else { nil }
    }

    var toolMessage: String? {
        switch self {
        case .toolFailed(let message): message
        case .failed(let failure): failure.message
        default: nil
        }
    }
}

struct ExecutorFailure: Equatable, Sendable {
    var status: Int?
    var code: String
    var reason: String?
    var message: String
    var retryable: Bool?
    var approval: ExecutorApproval?

    enum Kind: Equatable, Sendable {
        case nameTaken, sourceConflict, source, versionChanged, approvalRequired, transient, other
    }

    static let approvalCode = "ApprovalRequired"

    static func approvalRequired(_ approval: ExecutorApproval) -> ExecutorFailure {
        ExecutorFailure(code: approvalCode, message: approval.message, approval: approval)
    }

    var kind: Kind {
        switch code {
        case "AppNameTaken": return .nameTaken
        case "SourceError": return reason == "conflict" || (reason == nil && status == 409) ? .sourceConflict : .source
        case "AppVersionChanged": return .versionChanged
        case Self.approvalCode: return .approvalRequired
        default: return isTransient ? .transient : .other
        }
    }

    var isTransient: Bool {
        if let retryable { return retryable }
        guard let status, code != "ToolCallFailed" else { return false }
        return status >= 500 || status == 408 || status == 429
    }

    static func parse(_ error: JSONValue?) -> ExecutorFailure? {
        guard let error else { return nil }
        if let response = error["response"], let failure = fields(response, fallbackMessage: error["message"]?.string) {
            return failure
        }
        if let failure = fields(error, fallbackMessage: nil), error["status"] != nil { return failure }
        return (error["message"]?.string ?? error.string).flatMap(parse(text:))
    }

    static func parse(text: String) -> ExecutorFailure? {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        while rest.hasPrefix("Error:") { rest = rest.dropFirst("Error:".count).drop(while: \.isWhitespace) }
        if rest.hasPrefix("{"), let json = try? JSONValue.decode(Data(rest.utf8)) {
            return fields(json, fallbackMessage: nil)
        }
        return headline(String(rest))
    }

    private static func fields(_ json: JSONValue, fallbackMessage: String?) -> ExecutorFailure? {
        guard let code = json["code"]?.string, !code.isEmpty else { return nil }
        return ExecutorFailure(status: json["status"]?.int, code: code, reason: json["reason"]?.string,
                               message: json["message"]?.string ?? fallbackMessage ?? code, retryable: json["retryable"]?.bool)
    }

    private static func headline(_ text: String) -> ExecutorFailure? {
        guard let open = text.range(of: " (HTTP "), let close = text.range(of: "): ", range: open.upperBound..<text.endIndex),
              let status = Int(text[open.upperBound..<close.lowerBound]) else { return nil }
        let code = String(text[..<open.lowerBound])
        guard !code.isEmpty, code.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        var message = String(text[close.upperBound...])
        if let recovery = message.range(of: " Recovery: ") { message = String(message[..<recovery.lowerBound]) }
        return ExecutorFailure(status: status, code: code, message: message)
    }
}

enum ExecutorCredential: Codable, Equatable, Sendable {
    case oauth(clientID: String, tokens: ExecutorTokens)
    case personalToken(String, organization: String? = nil)

    var mcpURL: URL? {
        switch self {
        case .oauth: ExecutorConfig.mcpURL
        case .personalToken(_, let organization?): ExecutorConfig.personalTokenMCPURL(organization: organization)
        case .personalToken: nil
        }
    }

    var accessToken: String {
        switch self {
        case .oauth(_, let tokens): tokens.accessToken
        case .personalToken(let token, _): token
        }
    }
}

protocol ExecutorCredentialStore: Sendable {
    func credential() throws -> ExecutorCredential?
    func setCredential(_ credential: ExecutorCredential?) throws
    func clientID() throws -> String?
    func setClientID(_ id: String) throws
}

#if canImport(Security)
struct KeychainExecutorCredentialStore: ExecutorCredentialStore {
    var keychain = Keychain(service: "dev.rudek.orbit.executor")

    func credential() throws -> ExecutorCredential? {
        try keychain.data(account: "credential").flatMap { try? JSONDecoder().decode(ExecutorCredential.self, from: $0) }
    }

    func setCredential(_ credential: ExecutorCredential?) throws {
        if let credential {
            try keychain.set(try JSONEncoder().encode(credential), account: "credential")
        } else {
            try keychain.delete(account: "credential")
        }
    }

    func clientID() throws -> String? {
        try keychain.data(account: "client-id").map { String(decoding: $0, as: UTF8.self) }
    }

    func setClientID(_ id: String) throws {
        try keychain.set(Data(id.utf8), account: "client-id")
    }
}
#endif

struct PendingSignIn: Sendable {
    var authorizationURL: URL
    var tokenEndpoint: URL
    var clientID: String
    var verifier: String
    var state: String
}

struct MCPAuthorization: Equatable, Sendable {
    var token: String
    var endpoint: URL
}

protocol MCPAuthorizing: Sendable {
    func authorization() async throws -> MCPAuthorization
    func authorization(afterRejecting token: String) async throws -> MCPAuthorization
}

actor ExecutorAuth: MCPAuthorizing {
    private let store: any ExecutorCredentialStore
    private let http: any HTTPClient
    private let now: @Sendable () -> Date
    private var metadata: OAuthServerMetadata?
    private var refreshing: Task<ExecutorCredential, any Error>?

    init(store: any ExecutorCredentialStore, http: any HTTPClient, now: @escaping @Sendable () -> Date = { .now }) {
        self.store = store
        self.http = http
        self.now = now
    }

    func credential() -> ExecutorCredential? {
        try? store.credential()
    }

    #if canImport(CryptoKit)
    func beginSignIn() async throws -> PendingSignIn {
        let metadata = try await serverMetadata()
        let clientID: String
        if let stored = try store.clientID() {
            clientID = stored
        } else {
            let (data, response) = try await send(try ExecutorOAuth.registrationRequest(endpoint: metadata.registrationEndpoint))
            guard (200..<300).contains(response.statusCode) else { throw ExecutorError.signInFailed("registration (\(response.statusCode))") }
            clientID = try ExecutorOAuth.clientID(fromRegistration: data)
            try store.setClientID(clientID)
        }
        let pkce = PKCE.generate()
        let state = ExecutorOAuth.randomToken()
        return PendingSignIn(
            authorizationURL: ExecutorOAuth.authorizationURL(endpoint: metadata.authorizationEndpoint, clientID: clientID,
                                                             challenge: pkce.challenge, state: state),
            tokenEndpoint: metadata.tokenEndpoint, clientID: clientID, verifier: pkce.verifier, state: state)
    }
    #endif

    func completeSignIn(callback: URL, pending: PendingSignIn) async throws {
        let code = try ExecutorOAuth.code(fromCallback: callback, state: pending.state)
        let (data, response) = try await send(ExecutorOAuth.tokenRequest(endpoint: pending.tokenEndpoint, code: code,
                                                                          clientID: pending.clientID, verifier: pending.verifier))
        guard response.statusCode == 200 else {
            throw ExecutorError.signInFailed((try? JSONValue.decode(data))?["error_description"]?.string ?? "Token (\(response.statusCode))")
        }
        try store.setCredential(.oauth(clientID: pending.clientID, tokens: try ExecutorOAuth.tokens(from: data, now: now())))
    }

    func usePersonalToken(_ token: String) async throws {
        try store.setCredential(.personalToken(token, organization: try await organization(token: token)))
    }

    private func organization(token: String) async throws -> String {
        let (data, response) = try await send(ExecutorDiscoveryParser.whoamiRequest(token: token))
        switch response.statusCode {
        case 200: break
        case 401: throw ExecutorError.unauthorized
        case 403: throw ExecutorError.forbidden
        default: throw ExecutorError.server(response.statusCode)
        }
        guard let slug = (try? JSONValue.decode(data)).flatMap(ExecutorDiscoveryParser.organizationSlug(fromWhoami:)) else {
            throw ExecutorError.unreadableResponse("whoami")
        }
        return slug
    }

    private func withEndpoint(_ credential: ExecutorCredential) async throws -> (ExecutorCredential, URL) {
        if let url = credential.mcpURL { return (credential, url) }
        guard case .personalToken(let token, _) = credential else { throw ExecutorError.notConnected }
        let resolved = ExecutorCredential.personalToken(token, organization: try await organization(token: token))
        try store.setCredential(resolved)
        return (resolved, resolved.mcpURL!)
    }

    func signOut() async {
        if case .oauth(let clientID, let tokens)? = credential(),
           let endpoint = try? await serverMetadata().revocationEndpoint {
            _ = try? await send(ExecutorOAuth.revokeRequest(endpoint: endpoint, token: tokens.refreshToken ?? tokens.accessToken,
                                                            clientID: clientID))
        }
        try? store.setCredential(nil)
    }

    func authorization() async throws -> MCPAuthorization {
        guard var credential = credential() else { throw ExecutorError.notConnected }
        if case .oauth(_, let tokens) = credential, tokens.needsRefresh(at: now()), tokens.refreshToken != nil {
            credential = try await refreshed()
        }
        let (resolved, endpoint) = try await withEndpoint(credential)
        return MCPAuthorization(token: resolved.accessToken, endpoint: endpoint)
    }

    func authorization(afterRejecting token: String) async throws -> MCPAuthorization {
        guard let credential = credential() else { throw ExecutorError.notConnected }
        if credential.accessToken != token {
            let (resolved, endpoint) = try await withEndpoint(credential)
            return MCPAuthorization(token: resolved.accessToken, endpoint: endpoint)
        }
        guard case .oauth(_, let tokens) = credential, tokens.refreshToken != nil else { throw ExecutorError.unauthorized }
        let fresh = try await refreshed()
        return MCPAuthorization(token: fresh.accessToken, endpoint: ExecutorConfig.mcpURL)
    }

    private func refreshed() async throws -> ExecutorCredential {
        if let refreshing { return try await refreshing.value }
        let task = Task { try await performRefresh() }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private func performRefresh() async throws -> ExecutorCredential {
        guard case .oauth(let clientID, let tokens)? = credential(), let refreshToken = tokens.refreshToken else {
            throw ExecutorError.unauthorized
        }
        let metadata = try await serverMetadata()
        let (data, response) = try await send(ExecutorOAuth.refreshRequest(endpoint: metadata.tokenEndpoint,
                                                                            refreshToken: refreshToken, clientID: clientID))
        switch response.statusCode {
        case 200: break
        case 400, 401: throw ExecutorError.unauthorized
        default: throw ExecutorError.server(response.statusCode)
        }
        let credential = ExecutorCredential.oauth(clientID: clientID,
                                                  tokens: try ExecutorOAuth.tokens(from: data, now: now(), previousRefreshToken: refreshToken))
        try store.setCredential(credential)
        return credential
    }

    private func serverMetadata() async throws -> OAuthServerMetadata {
        if let metadata { return metadata }
        let (data, response) = try await send(URLRequest(url: ExecutorConfig.authorizationServerMetadataURL))
        guard response.statusCode == 200 else { throw ExecutorError.server(response.statusCode) }
        let loaded = try OAuthServerMetadata(data: data)
        metadata = loaded
        return loaded
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await ExecutorHTTP.send(request, with: http)
    }
}

enum ExecutorHTTP {
    static func send(_ request: URLRequest, with http: any HTTPClient) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await http.send(request)
        } catch AIError.network(let message) {
            throw ExecutorError.network(message)
        }
    }
}
