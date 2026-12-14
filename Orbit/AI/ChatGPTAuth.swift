import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// "Sign in with ChatGPT" the way Codex CLI does it (openai/codex, `codex-rs/login/src/device_code_auth.rs`):
/// a device code from auth.openai.com with Codex's public client id, polled until the person confirms it,
/// then the returned authorization code exchanged with the PKCE verifier the server hands back.
/// OpenAI does not offer this flow to third-party apps officially; it may change without notice.
enum ChatGPTAuth {
    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    static let issuer = URL(string: "https://auth.openai.com")!
    static let verificationURL = URL(string: "https://auth.openai.com/codex/device")!
    static let deviceRedirectURI = "https://auth.openai.com/deviceauth/callback"
    static let loginTimeout: TimeInterval = 15 * 60
    /// The JWT claim that carries the ChatGPT account and plan.
    static let authClaim = "https://api.openai.com/auth"

    static var userCodeURL: URL { issuer.appending(path: "api/accounts/deviceauth/usercode") }
    static var pollURL: URL { issuer.appending(path: "api/accounts/deviceauth/token") }
    static var tokenURL: URL { issuer.appending(path: "oauth/token") }

    static func userCodeRequest() throws -> URLRequest {
        try jsonRequest(userCodeURL, ["client_id": .string(clientID)])
    }

    static func deviceCode(from data: Data) throws -> ChatGPTDeviceCode {
        guard let json = try? JSONValue.decode(data), let id = json["device_auth_id"]?.string,
              let code = (json["user_code"] ?? json["usercode"])?.string else {
            throw ChatGPTAuthError.unreadable
        }
        let interval = json["interval"]?.int ?? json["interval"]?.string.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 5
        return ChatGPTDeviceCode(deviceAuthID: id, userCode: code, interval: max(interval, 1))
    }

    static func pollRequest(_ code: ChatGPTDeviceCode) throws -> URLRequest {
        try jsonRequest(pollURL, ["device_auth_id": .string(code.deviceAuthID), "user_code": .string(code.userCode)])
    }

    enum PollResult: Equatable {
        case pending
        case slowDown
        case authorized(code: String, verifier: String)
    }

    /// 403 and 404 mean the person has not confirmed the code yet.
    static func pollResult(status: Int, data: Data) throws -> PollResult {
        let json = try? JSONValue.decode(data)
        if status == 200 {
            guard let code = json?["authorization_code"]?.string, let verifier = json?["code_verifier"]?.string else {
                throw ChatGPTAuthError.unreadable
            }
            return .authorized(code: code, verifier: verifier)
        }
        let error = json?["error"]
        switch error?["code"]?.string ?? error?.string {
        case "deviceauth_authorization_pending": return .pending
        case "slow_down": return .slowDown
        default: break
        }
        if status == 403 || status == 404 { return .pending }
        throw ChatGPTAuthError.rejected(status)
    }

    static func exchangeRequest(code: String, verifier: String) -> URLRequest {
        formRequest(tokenURL, [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", deviceRedirectURI),
            ("client_id", clientID),
            ("code_verifier", verifier),
        ])
    }

    /// JSON, as Codex sends it (`TokenEncoding::Json` in `request_chatgpt_token_refresh`).
    static func refreshRequest(refreshToken: String) throws -> URLRequest {
        try jsonRequest(tokenURL, [
            "client_id": .string(clientID),
            "grant_type": "refresh_token",
            "refresh_token": .string(refreshToken),
        ])
    }

    /// A token response from the exchange or a refresh. A refresh may omit the refresh token or id token:
    /// the previous values stay.
    static func credentials(from data: Data, now: Date, previous: ChatGPTCredentials? = nil) throws -> ChatGPTCredentials {
        guard let json = try? JSONValue.decode(data), let access = json["access_token"]?.string, !access.isEmpty,
              let refresh = json["refresh_token"]?.string ?? previous?.refreshToken else {
            throw ChatGPTAuthError.unreadable
        }
        let accessClaims = claims(ofJWT: access)
        let idClaims = json["id_token"]?.string.flatMap(claims(ofJWT:))
        guard let account = accessClaims?[authClaim]?["chatgpt_account_id"]?.string
                ?? idClaims?[authClaim]?["chatgpt_account_id"]?.string ?? previous?.accountID else {
            throw ChatGPTAuthError.missingAccount
        }
        let expiresAt: Date = if let seconds = json["expires_in"]?.int {
            now.addingTimeInterval(TimeInterval(seconds))
        } else if let exp = accessClaims?["exp"]?.int {
            Date(timeIntervalSince1970: TimeInterval(exp))
        } else {
            now.addingTimeInterval(3600)
        }
        return ChatGPTCredentials(
            accessToken: access, refreshToken: refresh, accountID: account, expiresAt: expiresAt,
            email: idClaims?["email"]?.string ?? previous?.email,
            plan: (accessClaims?[authClaim]?["chatgpt_plan_type"] ?? idClaims?[authClaim]?["chatgpt_plan_type"])?.string ?? previous?.plan
        )
    }

    /// The payload of a JWT, unverified: only read for the account id, expiry and display details.
    static func claims(ofJWT token: String) -> JSONValue? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64).flatMap { try? JSONValue.decode($0) }
    }

    /// The refresh token is dead for good (Codex: 401, `invalid_grant`, or an expired, reused or revoked token).
    static func isPermanentRefreshFailure(status: Int, body: Data) -> Bool {
        let error = (try? JSONValue.decode(body))?["error"]
        let code = (error?["code"]?.string ?? error?.string)?.lowercased()
        return status == 401
            || (status == 400 && code == "invalid_grant")
            || ["refresh_token_expired", "refresh_token_reused", "refresh_token_invalidated"].contains(code)
    }

    private static func jsonRequest(_ url: URL, _ body: JSONValue) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try body.encoded()
        return request
    }

    private static func formRequest(_ url: URL, _ fields: [(String, String)]) -> URLRequest {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = fields.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)
        return request
    }
}

struct ChatGPTDeviceCode: Equatable, Sendable {
    var deviceAuthID: String
    /// What the person types on the verification page.
    var userCode: String
    /// Seconds between polls.
    var interval: Int
}

/// The signed-in ChatGPT account. Lives only in the Keychain, as JSON under the `chatgpt` provider.
struct ChatGPTCredentials: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var accountID: String
    var expiresAt: Date
    var email: String?
    var plan: String?
}

enum ChatGPTAuthError: Error, Equatable, LocalizedError {
    case unreadable
    case missingAccount
    case rejected(Int)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .unreadable: "Die Antwort von OpenAI bei der Anmeldung war nicht lesbar."
        case .missingAccount: "Die Anmeldung enthält kein ChatGPT-Konto. Melde dich mit einem Konto mit ChatGPT-Abo an."
        case .rejected(let status): "OpenAI hat die Anmeldung abgelehnt (\(status))."
        case .timedOut: "Der Code ist nach 15 Minuten abgelaufen. Starte die Anmeldung neu."
        }
    }
}

/// The device-code login: `start` shows the code, `complete` polls until it is confirmed and returns the tokens.
/// iOS suspends Orbit while another app is in front, which drops requests in flight; such errors only mean
/// "poll again".
struct ChatGPTDeviceLogin: Sendable {
    var http: any HTTPClient = URLSessionHTTPClient(passesURLErrors: true)
    var now: @Sendable () -> Date = { .now }
    var sleep: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    static let exchangeAttempts = 3

    static let transientCodes: Set<URLError.Code> = [
        .networkConnectionLost, .timedOut, .notConnectedToInternet, .dataNotAllowed, .cannotConnectToHost,
        .cannotFindHost, .dnsLookupFailed, .internationalRoamingOff, .callIsActive, .secureConnectionFailed,
    ]

    /// A dropped or suspended connection; `cancelled` counts unless the login itself was cancelled.
    static func isTransient(_ error: any Error) -> Bool {
        guard let error = error as? URLError else { return false }
        if error.code == .cancelled { return !Task.isCancelled }
        return transientCodes.contains(error.code)
    }

    func start() async throws -> ChatGPTDeviceCode {
        try await givingUp {
            let (data, response) = try await http.send(ChatGPTAuth.userCodeRequest())
            guard response.statusCode == 200 else { throw ChatGPTAuthError.rejected(response.statusCode) }
            return try ChatGPTAuth.deviceCode(from: data)
        }
    }

    func complete(_ code: ChatGPTDeviceCode) async throws -> ChatGPTCredentials {
        try await givingUp { try await poll(until: code) }
    }

    /// A URL error that ends the login: a cancellation when the login was cancelled, otherwise `AIError.network`.
    private func givingUp<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as URLError {
            if Task.isCancelled { throw CancellationError() }
            throw AIError.network(error.localizedDescription)
        }
    }

    private func poll(until code: ChatGPTDeviceCode) async throws -> ChatGPTCredentials {
        let deadline = now().addingTimeInterval(ChatGPTAuth.loginTimeout)
        var interval = code.interval
        while now() < deadline {
            switch try await poll(code) {
            case .authorized(let authorization, let verifier):
                return try await exchange(authorization, verifier: verifier)
            case .slowDown:
                interval += 5
            case .pending:
                break
            }
            try await sleep(interval)
        }
        throw ChatGPTAuthError.timedOut
    }

    private func poll(_ code: ChatGPTDeviceCode) async throws -> ChatGPTAuth.PollResult {
        do {
            let (data, response) = try await http.send(ChatGPTAuth.pollRequest(code))
            return try ChatGPTAuth.pollResult(status: response.statusCode, data: data)
        } catch let error where Self.isTransient(error) {
            return .pending
        }
    }

    private func exchange(_ authorization: String, verifier: String) async throws -> ChatGPTCredentials {
        var attempt = 1
        while true {
            do {
                let (tokens, response) = try await http.send(ChatGPTAuth.exchangeRequest(code: authorization, verifier: verifier))
                guard response.statusCode == 200 else { throw ChatGPTAuthError.rejected(response.statusCode) }
                return try ChatGPTAuth.credentials(from: tokens, now: now())
            } catch let error where Self.isTransient(error) && attempt < Self.exchangeAttempts {
                attempt += 1
                try await sleep(1)
            }
        }
    }
}

/// Lets a waiting poll run at once, for example when Orbit comes back to the foreground.
final class ChatGPTPollWaker: @unchecked Sendable {
    private let lock = NSLock()
    private var poked = false

    func poke() { lock.withLock { poked = true } }

    /// Sleeps up to `seconds` in one-second steps and returns early after `poke()`.
    func sleep(_ seconds: Int, step: @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(1)) }) async throws {
        for _ in 0..<max(seconds, 1) {
            if lock.withLock({ defer { poked = false }; return poked }) { return }
            try await step()
        }
    }
}

/// Serializes refreshes: a refresh token works once, so parallel requests share one refresh.
actor ChatGPTRefreshGate {
    static let shared = ChatGPTRefreshGate()
    private var running: Task<ChatGPTCredentials, any Error>?

    func run(_ work: @escaping @Sendable () async throws -> ChatGPTCredentials) async throws -> ChatGPTCredentials {
        if let running { return try await running.value }
        let task = Task { try await work() }
        running = task
        defer { running = nil }
        return try await task.value
    }
}

/// The stored ChatGPT login, refreshed shortly before it expires or after a 401.
struct ChatGPTSession: Sendable {
    var keys: any APIKeyStore
    var http: any HTTPClient = URLSessionHTTPClient()
    var now: @Sendable () -> Date = { .now }
    var gate: ChatGPTRefreshGate = .shared
    /// Refresh this long before the access token expires.
    static let refreshMargin: TimeInterval = 120

    func stored() -> ChatGPTCredentials? {
        guard let text = try? keys.key(for: .chatgpt), !text.isEmpty else { return nil }
        return try? JSONDecoder().decode(ChatGPTCredentials.self, from: Data(text.utf8))
    }

    func save(_ credentials: ChatGPTCredentials) throws {
        try keys.setKey(String(decoding: try JSONEncoder().encode(credentials), as: UTF8.self), for: .chatgpt)
    }

    func signOut() throws {
        try keys.deleteKey(for: .chatgpt)
    }

    func credentials() async throws -> ChatGPTCredentials {
        guard let stored = stored() else { throw AIError.missingKey(.chatgpt) }
        if stored.expiresAt.timeIntervalSince(now()) > Self.refreshMargin { return stored }
        return try await refresh(stale: stored)
    }

    /// Refreshes `stale`, unless another request has already replaced it.
    func refresh(stale: ChatGPTCredentials) async throws -> ChatGPTCredentials {
        try await gate.run {
            guard let current = stored() else { throw AIError.unauthorized(.chatgpt) }
            if current.accessToken != stale.accessToken { return current }
            let (data, response) = try await http.send(try ChatGPTAuth.refreshRequest(refreshToken: current.refreshToken))
            guard response.statusCode == 200 else {
                if ChatGPTAuth.isPermanentRefreshFailure(status: response.statusCode, body: data) {
                    try? signOut()
                    throw AIError.unauthorized(.chatgpt)
                }
                throw AIError.from(status: response.statusCode, body: data, provider: .chatgpt)
            }
            let refreshed = try ChatGPTAuth.credentials(from: data, now: now(), previous: current)
            try save(refreshed)
            return refreshed
        }
    }
}
