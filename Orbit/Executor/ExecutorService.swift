import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation

/// What `/mcp/whoami` says about the grant; the fields are read leniently.
struct ExecutorAccount: Equatable, Sendable {
    var organization: String?
    var approvalMode: String?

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
    /// The refresh token or personal token was rejected: "Nicht verbunden – erneut anmelden".
    private(set) var needsSignIn = false
    private(set) var account: ExecutorAccount?
    private var runningSyncs = 0
    var isSyncing: Bool { runningSyncs > 0 }
    /// Mini-apps, conflicts and sources as last synced.
    private(set) var syncState: ExecutorSyncState
    private(set) var lastSync: Date?
    private(set) var lastReport: MiniAppSyncReport?
    /// The last failed sync, publish or sign-in, shown in the Executor section.
    private(set) var lastError: String?
    private(set) var tasks: [T3Task]
    /// A paused call waiting for "Erlauben" or "Ablehnen".
    private(set) var pendingApproval: ExecutorApproval?
    /// The owner opened the browser approval page; resume only after they confirm.
    private(set) var approvalOpenedInBrowser = false
    /// "In Executor speichern": new and changed mini-apps from this phone are published.
    var publishMiniApps: Bool {
        didSet { defaults.set(publishMiniApps, forKey: "ExecutorPublishMiniApps") }
    }

    @ObservationIgnored private let auth: ExecutorAuth
    @ObservationIgnored private let session: MCPSession
    @ObservationIgnored private let syncer: MiniAppSyncer
    @ObservationIgnored private let browser: any ExecutorBrowsing
    @ObservationIgnored private let http: any HTTPClient
    @ObservationIgnored private let taskStore: T3TaskStore
    @ObservationIgnored private let defaults: UserDefaults
    /// Called after a sync wrote or deleted mini-apps.
    @ObservationIgnored var miniAppsChanged: @MainActor () -> Void = {}
    @ObservationIgnored private var approvalContinuation: CheckedContinuation<ExecutorApproval.Decision, Never>?

    var isConnected: Bool { connection != .disconnected && !needsSignIn }

    init(store: any ExecutorCredentialStore, http: any HTTPClient = URLSessionHTTPClient(), client: (any ExecutorToolCalling)? = nil,
         applier: MiniAppSyncApplier, stateStore: ExecutorSyncStateStore = .shared, defaults: UserDefaults = .standard,
         clientVersion: String) {
        auth = ExecutorAuth(store: store, http: http)
        session = MCPSession(auth: auth, http: http, clientVersion: clientVersion)
        let executorClient = ExecutorClient(session: session)
        syncer = MiniAppSyncer(client: client ?? executorClient, applier: applier, stateStore: stateStore)
        browser = (client as? any ExecutorBrowsing) ?? executorClient
        self.http = http
        taskStore = T3TaskStore(defaults: defaults)
        self.defaults = defaults
        connection = Self.connection(for: try? store.credential())
        let state = stateStore.load()
        syncState = state
        lastSync = state.lastSync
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
        guard let app = syncState.apps[miniAppID], app.fingerprint != nil else { return nil }
        return app.source ?? "Executor"
    }

    func hasConflict(_ miniAppID: String) -> Bool {
        syncState.apps[miniAppID]?.conflict != nil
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
        needsSignIn = false
        account = nil
        lastError = nil
    }

    private func connected() async {
        await session.reset()
        connection = Self.connection(for: await auth.credential())
        needsSignIn = false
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
            report(error)
        }
    }

    private func report(_ error: any Error, prefix: String? = nil) {
        if error as? ExecutorError == .unauthorized {
            needsSignIn = true
        }
        lastError = [prefix, Self.message(for: error)].compactMap { $0 }.joined(separator: " ")
        OrbitLog(source: .app, category: "executor").error(String(describing: error))
    }

    // MARK: Mini-apps

    /// Pulls Executor's changes, then pushes the phone's edits and deletions when "In Executor speichern" is on.
    func sync() async {
        guard isConnected else { return }
        runningSyncs += 1
        defer { runningSyncs -= 1 }
        do {
            let report = try await syncer.sync(push: publishMiniApps, approve: approver)
            lastReport = report
            lastSync = .now
            if report.signInRequired { needsSignIn = true }
            lastError = report.failed.isEmpty ? nil
                : "Nicht synchronisiert: " + report.failed.map { "\($0.id) (\($0.reason))" }.joined(separator: ", ")
            if report.changedApps { miniAppsChanged() }
        } catch {
            report(error)
            miniAppsChanged()
        }
        syncState = syncer.state()
    }

    /// On launch and foreground: at most once a minute.
    func syncIfStale() async {
        if let lastSync, Date.now.timeIntervalSince(lastSync) < 60 { return }
        await sync()
    }

    /// Writes a mini-app edited on this phone at once and publishes it after any running sync.
    /// `base` is the version the edit started from; when a sync replaced it meanwhile, the save becomes a conflict.
    func save(_ manifest: MiniAppManifest, base: MiniAppManifest?) throws {
        let recorded = try syncer.save(manifest, base: base, publish: publishMiniApps)
        Task {
            do {
                try await recorded.value
            } catch {
                report(error, prefix: "„\(manifest.name)“ ist nur auf diesem iPhone gespeichert.")
            }
            syncState = syncer.state()
            await sync()
        }
    }

    /// Deletes a mini-app after any running sync; Executor deletes it too, or a tombstone keeps it from coming back.
    func delete(id: String) async throws {
        defer { syncState = syncer.state() }
        try await syncer.delete(id: id)
        Task { await sync() }
    }

    /// "Executor-Version übernehmen" or "Lokal behalten".
    func resolveConflict(id: String, keepPhone: Bool) async {
        do {
            if try await syncer.resolve(id: id, keepPhone: keepPhone) { miniAppsChanged() }
        } catch {
            report(error)
        }
        syncState = syncer.state()
        if keepPhone { await sync() }
    }

    // MARK: T3 Code

    func sendTask(_ instruction: String, miniApp: MiniAppManifest?) async throws -> T3Task {
        try await launchThread(title: T3TaskRequest.title(instruction: instruction, miniApp: miniApp),
                               message: T3TaskRequest.prompt(instruction: instruction, miniApp: miniApp))
    }

    /// Starts a T3 Code thread in the Orbit project with `message` as its first prompt.
    func launchThread(title: String, message: String) async throws -> T3Task {
        guard isConnected else { throw ExecutorError.notConnected }
        let value: JSONValue
        do {
            value = try await syncer.client.perform(ExecutorConfig.Tool.t3ThreadLaunch,
                                                    input: T3TaskRequest.launchInput(title: title, message: message, clientRequestID: UUID()),
                                                    approve: approver)
        } catch ExecutorError.unauthorized {
            needsSignIn = true
            throw ExecutorError.unauthorized
        }
        let task = try T3TaskRequest.task(fromLaunch: value, title: title, now: .now)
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

    // MARK: Chat

    /// The chat's Executor tools while Orbit is connected; nil otherwise, so the chat offers none.
    /// The token stays inside the MCP session: the chat only sees tool paths and results.
    func chatTools() -> ExecutorChatTools? {
        guard isConnected else { return nil }
        return ExecutorChatTools(caller: syncer.client, browser: browser, approve: approver)
    }

    // MARK: Approvals

    private var approver: @Sendable (ExecutorApproval) async -> ExecutorApproval.Decision {
        { [weak self] approval in await self?.ask(approval) ?? .cancel }
    }

    private func ask(_ approval: ExecutorApproval) async -> ExecutorApproval.Decision {
        guard approvalContinuation == nil else { return .cancel }
        approvalOpenedInBrowser = false
        pendingApproval = approval
        return await withCheckedContinuation { approvalContinuation = $0 }
    }

    func openedApprovalInBrowser() {
        approvalOpenedInBrowser = true
    }

    func answer(_ decision: ExecutorApproval.Decision) {
        pendingApproval = nil
        approvalOpenedInBrowser = false
        approvalContinuation?.resume(returning: decision)
        approvalContinuation = nil
    }

    nonisolated static func message(for error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
