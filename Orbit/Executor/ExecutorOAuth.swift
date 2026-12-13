import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The endpoints from Executor's authorization server metadata, read at runtime.
struct OAuthServerMetadata: Equatable, Sendable {
    var authorizationEndpoint: URL
    var tokenEndpoint: URL
    var registrationEndpoint: URL
    var revocationEndpoint: URL?

    init(authorizationEndpoint: URL, tokenEndpoint: URL, registrationEndpoint: URL, revocationEndpoint: URL? = nil) {
        self.authorizationEndpoint = authorizationEndpoint
        self.tokenEndpoint = tokenEndpoint
        self.registrationEndpoint = registrationEndpoint
        self.revocationEndpoint = revocationEndpoint
    }

    init(data: Data) throws {
        let json = try? JSONValue.decode(data)
        func url(_ key: String) -> URL? { json?[key]?.string.flatMap(URL.init(string:)) }
        guard let authorization = url("authorization_endpoint"), let token = url("token_endpoint"),
              let registration = url("registration_endpoint") else {
            throw ExecutorError.signInFailed("Die Anmeldedaten von Executor sind unvollständig.")
        }
        self.init(authorizationEndpoint: authorization, tokenEndpoint: token, registrationEndpoint: registration,
                  revocationEndpoint: url("revocation_endpoint"))
    }
}

/// Access and refresh token of an OAuth grant.
struct ExecutorTokens: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date?

    /// Refreshes a minute early so a request does not start with a token about to expire.
    func needsRefresh(at now: Date) -> Bool {
        expiresAt.map { $0.timeIntervalSince(now) < 60 } ?? false
    }
}

#if canImport(CryptoKit)
/// RFC 7636 proof key: a random verifier and its S256 challenge.
struct PKCE: Equatable, Sendable {
    var verifier: String
    var challenge: String

    init(verifier: String) {
        self.verifier = verifier
        challenge = ExecutorOAuth.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func generate() -> PKCE {
        PKCE(verifier: ExecutorOAuth.randomToken())
    }
}
#endif

/// Requests and parsing for OAuth 2.1 with PKCE and dynamic client registration.
enum ExecutorOAuth {
    static func registrationRequest(endpoint: URL) throws -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: JSONValue = [
            "client_name": .string(ExecutorConfig.clientName),
            "redirect_uris": [.string(ExecutorConfig.redirectURI)],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none",
            "scope": .string(ExecutorConfig.scope),
        ]
        request.httpBody = try body.encoded()
        return request
    }

    static func clientID(fromRegistration data: Data) throws -> String {
        guard let id = (try? JSONValue.decode(data))?["client_id"]?.string, !id.isEmpty else {
            throw ExecutorError.signInFailed("Executor hat Orbit nicht als App registriert.")
        }
        return id
    }

    static func authorizationURL(endpoint: URL, clientID: String, challenge: String, state: String) -> URL {
        endpoint.appending(queryItems: [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: ExecutorConfig.redirectURI),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "scope", value: ExecutorConfig.scope),
            URLQueryItem(name: "resource", value: ExecutorConfig.resource),
            URLQueryItem(name: "state", value: state),
        ])
    }

    /// The authorization code from the redirect, after checking `state`.
    static func code(fromCallback url: URL, state: String) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard url.scheme == ExecutorConfig.callbackScheme, value("state") == state else {
            throw ExecutorError.signInFailed("Die Antwort der Anmeldung passt nicht zu dieser Anfrage.")
        }
        if let error = value("error") {
            if error == "access_denied" { throw ExecutorError.signInCancelled }
            throw ExecutorError.signInFailed(value("error_description") ?? error)
        }
        guard let code = value("code"), !code.isEmpty else {
            throw ExecutorError.signInFailed("Die Anmeldung hat keinen Code geliefert.")
        }
        return code
    }

    static func tokenRequest(endpoint: URL, code: String, clientID: String, verifier: String) -> URLRequest {
        formRequest(endpoint, [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", ExecutorConfig.redirectURI),
            ("client_id", clientID),
            ("code_verifier", verifier),
            ("resource", ExecutorConfig.resource),
        ])
    }

    static func refreshRequest(endpoint: URL, refreshToken: String, clientID: String) -> URLRequest {
        formRequest(endpoint, [
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("client_id", clientID),
            ("resource", ExecutorConfig.resource),
        ])
    }

    static func revokeRequest(endpoint: URL, token: String, clientID: String) -> URLRequest {
        formRequest(endpoint, [("token", token), ("client_id", clientID)])
    }

    /// A token response. A refresh may omit `refresh_token`; the previous one then stays valid.
    static func tokens(from data: Data, now: Date, previousRefreshToken: String? = nil) throws -> ExecutorTokens {
        let json = try? JSONValue.decode(data)
        guard let access = json?["access_token"]?.string, !access.isEmpty else {
            let reason = json?["error_description"]?.string ?? json?["error"]?.string
            throw ExecutorError.signInFailed(reason ?? "Executor hat kein Token ausgestellt.")
        }
        if let type = json?["token_type"]?.string, type.lowercased() != "bearer" {
            throw ExecutorError.signInFailed("Unbekannter Token-Typ \(type).")
        }
        let expiresIn = json?["expires_in"]?.int
        return ExecutorTokens(accessToken: access,
                              refreshToken: json?["refresh_token"]?.string ?? previousRefreshToken,
                              expiresAt: expiresIn.map { now.addingTimeInterval(TimeInterval($0)) })
    }

    /// `application/x-www-form-urlencoded`: everything but unreserved characters is escaped.
    static func formRequest(_ endpoint: URL, _ fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        request.httpBody = Data(fields.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")"
        }.joined(separator: "&").utf8)
        return request
    }

    /// 32 random bytes, base64url: a PKCE verifier or an OAuth `state`.
    static func randomToken() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
