import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation

/// What `/mcp/whoami` says about the grant; the fields are read leniently.
struct ExecutorAccount: Equatable, Sendable {
    var organization: String?
    var approvalMode: String?

    init(organization: String? = nil, approvalMode: String? = nil) {
        self.organization = organization
        self.approvalMode = approvalMode
    }

    init(json: JSONValue) {
        let organization = json["organization"]
        self.organization = organization?["name"]?.string ?? organization?["slug"]?.string ?? organization?.string
            ?? json["organizationSlug"]?.string
        approvalMode = json["approvalMode"]?.string ?? json["approval_mode"]?.string ?? json["grant"]?["approvalMode"]?.string
    }

    var approvalTitle: String? {
        switch approvalMode {
        case "automatic": "Automatisch"
        case "model": "In Orbit bestätigen"
        case "browser": "Im Browser"
        case "native": "Im Client"
        default: approvalMode
        }
    }
}

/// Orbit's connection to Executor for the views: sign-in state, mini-app sync, publishing,
/// T3 Code tasks and approval pauses.
@MainActor
@Observable
final class ExecutorService {
    enum Connection: Equatable {
        case disconnected, oauth, personalToken
    }

    private(set) var connection: Connection
    private(set) var account: ExecutorAccount?
    private(set) var isSyncing = false
    private(set) var lastSync: Date?
    private(set) var lastReport: MiniAppSyncReport?
    /// The last failed sync, publish or sign-in, shown in the Executor section.
    private(set) var lastError: String?
    private(set) var tasks: [T3Task]
    /// A paused call waiting for "Erlauben" or "Ablehnen".
    private(set) var pendingApproval: ExecutorApproval?
    /// "In Executor speichern": new and changed mini-apps from this phone are published.
    var publishMiniApps: Bool {
        didSet { defaults.set(publishMiniApps, forKey: "ExecutorPublishMiniApps") }
    }

    @ObservationIgnored private let auth: ExecutorAuth
    @ObservationIgnored private let session: MCPSession
    @ObservationIgnored private let syncer: MiniAppSyncer
    @ObservationIgnored private let http: any HTTPClient
    @ObservationIgnored private let taskStore: T3TaskStore
    @ObservationIgnored private let defaults: UserDefaults
    /// Called after a sync wrote or deleted mini-apps.
    @ObservationIgnored var miniAppsChanged: @MainActor () -> Void = {}
    @ObservationIgnored private var approvalContinuation: CheckedContinuation<ExecutorApproval.Decision, Never>?

    var isConnected: Bool { connection != .disconnected }

    init(store: any ExecutorCredentialStore, http: any HTTPClient = URLSessionHTTPClient(), client: (any ExecutorToolCalling)? = nil,
         applier: MiniAppSyncApplier, stateStore: ExecutorSyncStateStore = .shared, defaults: UserDefaults = .standard,
         clientVersion: String) {
        auth = ExecutorAuth(store: store, http: http)
        session = MCPSession(auth: auth, http: http, clientVersion: clientVersion)
        syncer = MiniAppSyncer(client: client ?? ExecutorClient(session: session), applier: applier, stateStore: stateStore)
        self.http = http
        taskStore = T3TaskStore(defaults: defaults)
        self.defaults = defaults
        connection = Self.connection(for: try? store.credential())
        lastSync = stateStore.load().lastSync
        tasks = taskStore.load()
        publishMiniApps = defaults.object(forKey: "ExecutorPublishMiniApps") as? Bool ?? true
    }

    private static func connection(for credential: ExecutorCredential?) -> Connection {
        switch credential {
        case .oauth?: .oauth
        case .personalToken?: .personalToken
        case nil: .disconnected
        }
    }

    /// The source a synced mini-app came from, or nil for one that only exists on this phone.
    func source(of miniAppID: String) -> String? {
        syncer.stateStore.load().apps[miniAppID].map { $0.source ?? "Executor" }
    }

    // MARK: Connection

    /// OAuth: `authenticate` shows the browser sheet and returns the redirect URL.
    func signIn(authenticate: (URL) async throws -> URL) async {
        #if canImport(CryptoKit)
        do {
            let pending = try await auth.beginSignIn()
            let callback = try await authenticate(pending.authorizationURL)
            try await auth.completeSignIn(callback: callback, pending: pending)
            await connected()
        } catch ExecutorError.signInCancelled {
        } catch {
            lastError = Self.message(for: error)
        }
        #endif
    }

    func usePersonalToken(_ token: String) async {
        do {
            try await auth.usePersonalToken(token)
            await connected()
        } catch {
            lastError = Self.message(for: error)
        }
    }

    func disconnect() async {
        await auth.signOut()
        await session.reset()
        connection = .disconnected
        account = nil
        lastError = nil
    }

    private func connected() async {
        await session.reset()
        connection = Self.connection(for: await auth.credential())
        lastError = nil
        await refreshAccount()
        await sync()
    }

    func refreshAccount() async {
        guard isConnected else { return }
        do {
            let authorization = try await auth.authorization()
            var request = URLRequest(url: ExecutorConfig.whoamiURL)
            request.setValue("Bearer \(authorization.token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await ExecutorHTTP.send(request, with: http)
            guard response.statusCode == 200, let json = try? JSONValue.decode(data) else { return }
            account = ExecutorAccount(json: json)
        } catch {
            lastError = Self.message(for: error)
        }
    }

    // MARK: Mini-apps

    func sync() async {
        guard isConnected, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let report = try await syncer.sync(approve: approver)
            lastReport = report
            lastSync = .now
            lastError = nil
            if report.changedApps { miniAppsChanged() }
        } catch {
            lastError = Self.message(for: error)
        }
    }

    /// On launch and foreground: at most once a minute.
    func syncIfStale() async {
        if let lastSync, Date.now.timeIntervalSince(lastSync) < 60 { return }
        await sync()
    }

    /// Publishes a mini-app saved on this phone when connected and "In Executor speichern" is on.
    func publish(_ manifest: MiniAppManifest) async {
        guard isConnected, publishMiniApps else { return }
        do {
            try await syncer.publish(manifest, approve: approver)
        } catch {
            lastError = "„\(manifest.name)“ ist nur auf diesem iPhone gespeichert. \(Self.message(for: error))"
        }
    }

    // MARK: T3 Code

    func sendTask(_ instruction: String, miniApp: MiniAppManifest?) async throws -> T3Task {
        guard isConnected else { throw ExecutorError.notConnected }
        let title = T3TaskRequest.title(instruction: instruction, miniApp: miniApp)
        let value = try await syncer.client.perform(ExecutorConfig.Tool.t3ThreadLaunch,
                                                    input: T3TaskRequest.launchInput(instruction: instruction, miniApp: miniApp, clientRequestID: UUID()),
                                                    approve: approver)
        let task = try T3TaskRequest.task(fromLaunch: value, title: title, miniAppID: miniApp?.id, now: .now)
        tasks.removeAll { $0.threadID == task.threadID }
        tasks.insert(task, at: 0)
        taskStore.save(tasks)
        return task
    }

    /// Reads the status of every task that is not finished yet.
    func refreshTasks() async {
        guard isConnected else { return }
        for task in tasks where task.isActive {
            guard let value = try? await syncer.client.perform(ExecutorConfig.Tool.t3ThreadRead,
                                                               input: T3TaskRequest.readInput(threadID: task.threadID), approve: approver),
                  let updated = try? T3TaskRequest.update(task, fromRead: value),
                  let index = tasks.firstIndex(where: { $0.threadID == task.threadID }) else { continue }
            tasks[index] = updated
        }
        taskStore.save(tasks)
    }

    func removeTask(_ task: T3Task) {
        tasks.removeAll { $0.threadID == task.threadID }
        taskStore.save(tasks)
    }

    // MARK: Approvals

    private var approver: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision {
        { [weak self] approval in await self?.ask(approval) ?? .cancel }
    }

    private func ask(_ approval: ExecutorApproval) async -> ExecutorApproval.Decision {
        guard approvalContinuation == nil else { return .cancel }
        pendingApproval = approval
        return await withCheckedContinuation { approvalContinuation = $0 }
    }

    func answer(_ decision: ExecutorApproval.Decision) {
        pendingApproval = nil
        approvalContinuation?.resume(returning: decision)
        approvalContinuation = nil
    }

    static func message(for error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
