import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

/// Answers each request with the handler's status, headers and body; no network.
final class ScriptedHTTP: HTTPClient, @unchecked Sendable {
    typealias Reply = (status: Int, headers: [String: String], body: String)
    private let lock = NSLock()
    private let handler: @Sendable (URLRequest, Int) -> Reply
    private(set) var requests: [URLRequest] = []

    init(_ handler: @escaping @Sendable (URLRequest, Int) -> Reply) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let index = lock.withLock {
            requests.append(request)
            return requests.count - 1
        }
        let reply = handler(request, index)
        return (Data(reply.body.utf8), HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!)
    }
}

final class FakeCredentialStore: ExecutorCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ExecutorCredential?
    private var client: String?

    init(_ credential: ExecutorCredential? = nil, clientID: String? = nil) {
        stored = credential
        client = clientID
    }

    func credential() throws -> ExecutorCredential? { lock.withLock { stored } }
    func setCredential(_ credential: ExecutorCredential?) throws { lock.withLock { stored = credential } }
    func clientID() throws -> String? { lock.withLock { client } }
    func setClientID(_ id: String) throws { lock.withLock { client = id } }
}

enum ExecutorFixtures {
    static let metadata = """
    {"issuer":"https://executor.sh/api/auth","authorization_endpoint":"https://executor.sh/api/auth/oauth2/authorize",
     "token_endpoint":"https://executor.sh/api/auth/oauth2/token","registration_endpoint":"https://executor.sh/api/auth/oauth2/register",
     "revocation_endpoint":"https://executor.sh/api/auth/oauth2/revoke","code_challenge_methods_supported":["S256"]}
    """

    static func body(_ request: URLRequest) -> String {
        String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    }

    static func form(_ request: URLRequest) -> [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = body(request)
        return Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, last in last })
    }
}

struct ExecutorOAuthTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func readsTheServerMetadata() throws {
        let metadata = try OAuthServerMetadata(data: Data(ExecutorFixtures.metadata.utf8))
        #expect(metadata.authorizationEndpoint.absoluteString == "https://executor.sh/api/auth/oauth2/authorize")
        #expect(metadata.tokenEndpoint.absoluteString == "https://executor.sh/api/auth/oauth2/token")
        #expect(metadata.registrationEndpoint.absoluteString == "https://executor.sh/api/auth/oauth2/register")
        #expect(metadata.revocationEndpoint?.absoluteString == "https://executor.sh/api/auth/oauth2/revoke")
        #expect(throws: ExecutorError.self) { try OAuthServerMetadata(data: Data("{}".utf8)) }
    }

    @Test func registersAPublicNativeClient() throws {
        let request = try ExecutorOAuth.registrationRequest(endpoint: URL(string: "https://executor.sh/api/auth/oauth2/register")!)
        #expect(request.httpMethod == "POST")
        let body = try JSONValue.decode(request.httpBody!)
        #expect(body["client_name"] == "Orbit iOS")
        #expect(body["redirect_uris"] == ["dev.rudek.orbit:/oauth/executor"])
        #expect(body["grant_types"] == ["authorization_code", "refresh_token"])
        #expect(body["token_endpoint_auth_method"] == "none")
        #expect(body["scope"] == "mcp offline_access")
        #expect(try ExecutorOAuth.clientID(fromRegistration: Data(#"{"client_id":"abc","application_type":"native"}"#.utf8)) == "abc")
    }

    @Test func buildsTheAuthorizationURL() throws {
        let url = ExecutorOAuth.authorizationURL(endpoint: URL(string: "https://executor.sh/api/auth/oauth2/authorize")!,
                                                 clientID: "client 1", challenge: "CHALLENGE", state: "STATE")
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(components.host == "executor.sh")
        #expect(items == [
            "response_type": "code", "client_id": "client 1", "redirect_uri": "dev.rudek.orbit:/oauth/executor",
            "code_challenge": "CHALLENGE", "code_challenge_method": "S256", "scope": "mcp offline_access",
            "resource": "https://mcp.executor.sh/mcp", "state": "STATE",
        ])
    }

    @Test func checksTheCallback() throws {
        #expect(try ExecutorOAuth.code(fromCallback: URL(string: "dev.rudek.orbit:/oauth/executor?code=C1&state=S")!, state: "S") == "C1")
        #expect(throws: ExecutorError.self) {
            try ExecutorOAuth.code(fromCallback: URL(string: "dev.rudek.orbit:/oauth/executor?code=C1&state=other")!, state: "S")
        }
        #expect(throws: ExecutorError.signInCancelled) {
            try ExecutorOAuth.code(fromCallback: URL(string: "dev.rudek.orbit:/oauth/executor?error=access_denied&state=S")!, state: "S")
        }
    }

    @Test func exchangesAndRefreshesWithFormBodies() {
        let endpoint = URL(string: "https://executor.sh/api/auth/oauth2/token")!
        let exchange = ExecutorOAuth.tokenRequest(endpoint: endpoint, code: "c/1+2", clientID: "cid", verifier: "v")
        #expect(exchange.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(ExecutorFixtures.body(exchange).contains("redirect_uri=dev.rudek.orbit%3A%2Foauth%2Fexecutor"))
        #expect(ExecutorFixtures.form(exchange) == [
            "grant_type": "authorization_code", "code": "c/1+2", "redirect_uri": "dev.rudek.orbit:/oauth/executor",
            "client_id": "cid", "code_verifier": "v", "resource": "https://mcp.executor.sh/mcp",
        ])
        let refresh = ExecutorOAuth.refreshRequest(endpoint: endpoint, refreshToken: "r", clientID: "cid")
        #expect(ExecutorFixtures.form(refresh)["grant_type"] == "refresh_token")
        #expect(ExecutorFixtures.form(refresh)["refresh_token"] == "r")
    }

    @Test func parsesTokenResponses() throws {
        let tokens = try ExecutorOAuth.tokens(
            from: Data(#"{"access_token":"A","token_type":"Bearer","expires_in":3600,"refresh_token":"R","scope":"mcp offline_access"}"#.utf8),
            now: now)
        #expect(tokens == ExecutorTokens(accessToken: "A", refreshToken: "R", expiresAt: now.addingTimeInterval(3600)))
        #expect(!tokens.needsRefresh(at: now))
        #expect(tokens.needsRefresh(at: now.addingTimeInterval(3570)))
        let refreshed = try ExecutorOAuth.tokens(from: Data(#"{"access_token":"B","token_type":"bearer"}"#.utf8), now: now,
                                                 previousRefreshToken: "R")
        #expect(refreshed.refreshToken == "R")
        #expect(refreshed.expiresAt == nil)
        #expect(throws: ExecutorError.signInFailed("invalid code")) {
            try ExecutorOAuth.tokens(from: Data(#"{"error":"invalid_grant","error_description":"invalid code"}"#.utf8), now: now)
        }
    }

    #if canImport(CryptoKit)
    @Test func pkceMatchesRFC7636() {
        #expect(PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk").challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let generated = PKCE.generate()
        #expect(generated.verifier.count == 43)
        #expect(generated != PKCE.generate())
    }
    #endif

    @Test func refreshesAnExpiringTokenOnceAndKeepsIt() async throws {
        let store = FakeCredentialStore(.oauth(clientID: "cid", tokens: ExecutorTokens(accessToken: "old", refreshToken: "R",
                                                                                         expiresAt: now.addingTimeInterval(10))))
        let http = ScriptedHTTP { request, _ in
            if request.url?.path.hasSuffix("oauth-authorization-server") == true { return (200, [:], ExecutorFixtures.metadata) }
            return (200, [:], #"{"access_token":"new","token_type":"Bearer","expires_in":3600,"refresh_token":"R2"}"#)
        }
        let auth = ExecutorAuth(store: store, http: http, now: { [now] in now })
        let authorization = try await auth.authorization()
        #expect(authorization == MCPAuthorization(token: "new", endpoint: ExecutorConfig.mcpURL))
        #expect(try store.credential() == .oauth(clientID: "cid", tokens: ExecutorTokens(accessToken: "new", refreshToken: "R2",
                                                                                          expiresAt: now.addingTimeInterval(3600))))
        #expect(try await auth.authorization().token == "new")
        #expect(http.requests.count == 2)
    }

    @Test func aPersonalTokenUsesTheOrganizationEndpointAndCannotRefresh() async throws {
        let auth = ExecutorAuth(store: FakeCredentialStore(.personalToken("pat", organization: "acme")), http: ScriptedHTTP { _, _ in (500, [:], "") })
        #expect(try await auth.authorization() == MCPAuthorization(token: "pat", endpoint: URL(string: "https://mcp.executor.sh/org/acme/mcp")!))
        await #expect(throws: ExecutorError.unauthorized) { try await auth.authorization(afterRejecting: "pat") }
    }

    @Test func aPersonalTokenReadsItsOrganizationFromWhoami() async throws {
        let store = FakeCredentialStore(nil)
        let http = ScriptedHTTP { request, _ in
            #expect(request.url == ExecutorConfig.whoamiURL)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer pat")
            return (200, [:], #"{"organization":{"id":"o1","slug":"acme","name":"Acme"},"mode":"automatic"}"#)
        }
        let auth = ExecutorAuth(store: store, http: http)
        try await auth.usePersonalToken("pat")
        #expect(try store.credential() == .personalToken("pat", organization: "acme"))
        #expect(try await auth.authorization().endpoint == URL(string: "https://mcp.executor.sh/org/acme/mcp")!)
        #expect(http.requests.count == 1)
    }

    @Test func aStoredPersonalTokenWithoutOrganizationLooksItUpOnce() async throws {
        let legacy = Data(#"{"personalToken":{"_0":"pat"}}"#.utf8)
        let store = FakeCredentialStore(try JSONDecoder().decode(ExecutorCredential.self, from: legacy))
        let http = ScriptedHTTP { _, _ in (200, [:], #"{"organization":{"slug":"acme"}}"#) }
        let auth = ExecutorAuth(store: store, http: http)
        #expect(try await auth.authorization().endpoint == URL(string: "https://mcp.executor.sh/org/acme/mcp")!)
        #expect(try await auth.authorization().endpoint == URL(string: "https://mcp.executor.sh/org/acme/mcp")!)
        #expect(http.requests.count == 1)
    }

    @Test func aRejectedPersonalTokenIsNotStored() async throws {
        let store = FakeCredentialStore(nil)
        let auth = ExecutorAuth(store: store, http: ScriptedHTTP { _, _ in (401, [:], "") })
        await #expect(throws: ExecutorError.unauthorized) { try await auth.usePersonalToken("bad") }
        #expect(try store.credential() == nil)
    }

    @Test func aRevokedGrantAsksForANewSignIn() async throws {
        let store = FakeCredentialStore(.oauth(clientID: "cid", tokens: ExecutorTokens(accessToken: "A", refreshToken: "R")))
        let http = ScriptedHTTP { request, _ in
            request.url?.path.hasSuffix("oauth-authorization-server") == true ? (200, [:], ExecutorFixtures.metadata) : (400, [:], #"{"error":"invalid_grant"}"#)
        }
        let auth = ExecutorAuth(store: store, http: http)
        await #expect(throws: ExecutorError.unauthorized) { try await auth.authorization(afterRejecting: "A") }
    }
}
