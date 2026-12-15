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
        case "automatic": "Automatic"
        case "model": "Confirm in Orbit"
        case "browser": "In the browser"
        case "native": "In the client"
        default: approvalMode
        }
    }
}

/// Orbit's connection to Executor for the views: sign-in state, mini-app sync, publishing,
/// coding agent builds and approval pauses.
@MainActor
@Observable
final class ExecutorService {
    enum Connection: Equatable {
        case disconnected, oauth, personalToken
    }

    private(set) var connection: Connection
    /// The refresh token or personal token was rejected: "Not connected – sign in again".
    private(set) var needsSignIn = false
    private(set) var account: ExecutorAccount?
    private var runningSyncs = 0
    var isSyncing: Bool { runningSyncs > 0 }
    private(set) var lastSync: Date?
    private(set) var lastReport: OrbitSyncReport?
    /// Publishes from this phone that are not in Executor yet: offline, or blocked by a change elsewhere.
    private(set) var drafts: [OrbitPublishOperation] = []
    /// The Executor organization of the last sync; drafts of another one are only shown, never published.
    private(set) var organization: String? {
        didSet { defaults.set(organization, forKey: Self.organizationKey) }
    }
    /// The last failed sync, publish or sign-in, shown in the Executor section.
    private(set) var lastError: String?
    /// Organization and coding agent accounts, found after sign-in.
    private(set) var discovery: ExecutorDiscovery
    /// The agent complex apps go to.
    var codingAgent: CodingAgent {
        didSet {
            agentStore.save(codingAgent)
            agentPausedUntil = nil
        }
    }
    /// The last "Test connection" per agent.
    private(set) var agentChecks: [CodingAgent: AgentCheck] = [:]
    private(set) var isDetecting = false
    /// A detection finished since launch, so "no account" is an answer rather than "not looked yet".
    private(set) var accountsChecked = false
    /// Why the last detection failed while no account is known, for Settings › Executor; nil after a success.
    private(set) var detectionFailure: String?
    /// A paused call waiting for "Erlauben" or "Ablehnen".
    private(set) var pendingApproval: ExecutorApproval?
    /// The owner opened the browser approval page; resume only after they confirm.
    private(set) var approvalOpenedInBrowser = false

    @ObservationIgnored private let auth: ExecutorAuth
    @ObservationIgnored private let session: MCPSession
    @ObservationIgnored private let client: any ExecutorToolCalling
    @ObservationIgnored private let appStore: OrbitAppStore
    @ObservationIgnored private let traits: OrbitAppTraitsStore
    @ObservationIgnored private let operations: OrbitPublishStore
    /// Rebuilt on sign-in, so a new account reads its own organization.
    @ObservationIgnored private var appSyncer: OrbitAppSyncer!
    @ObservationIgnored private var publisher: OrbitPublisher!
    @ObservationIgnored private let browser: any ExecutorBrowsing
    @ObservationIgnored private let http: any HTTPClient
    @ObservationIgnored private let agentStore: CodingAgentStore
    @ObservationIgnored private let cleanupStore: AgentCleanupStore
    @ObservationIgnored private var cleanupRun: Task<Void, Never>?
    @ObservationIgnored private let discoveryStore: ExecutorDiscoveryStore
    @ObservationIgnored private var detection: Task<Void, Never>?
    /// Why the last detection failed (e.g. offline), so a launch says that rather than "no account".
    @ObservationIgnored private var detectionError: (any Error)?
    /// The coding agent failed to answer: app builds stay in Orbit until then.
    @ObservationIgnored private var agentPausedUntil: Date?
    @ObservationIgnored private let defaults: UserDefaults
    /// Called after a sync, publish, rollback or delete changed the installed apps.
    @ObservationIgnored var miniAppsChanged: @MainActor () -> Void = {}
    @ObservationIgnored private var approvalContinuation: CheckedContinuation<ExecutorApproval.Decision, Never>?

    var isConnected: Bool { connection != .disconnected && !needsSignIn }

    init(store: any ExecutorCredentialStore, http: any HTTPClient = URLSessionHTTPClient(), client: (any ExecutorToolCalling)? = nil,
         appStore: OrbitAppStore = .shared, traits: OrbitAppTraitsStore = .shared, operations: OrbitPublishStore = .shared,
         defaults: UserDefaults = .standard, clientVersion: String) {
        auth = ExecutorAuth(store: store, http: http)
        session = MCPSession(auth: auth, http: http, clientVersion: clientVersion)
        let executorClient = ExecutorClient(session: session)
        let caller = client ?? executorClient
        self.client = caller
        self.appStore = appStore
        self.traits = traits
        self.operations = operations
        browser = (client as? any ExecutorBrowsing) ?? executorClient
        self.http = http
        agentStore = CodingAgentStore(defaults: defaults)
        cleanupStore = AgentCleanupStore(defaults: defaults)
        codingAgent = agentStore.load()
        discoveryStore = ExecutorDiscoveryStore(defaults: defaults)
        discovery = discoveryStore.load()
        self.defaults = defaults
        connection = Self.connection(for: try? store.credential())
        lastSync = defaults.object(forKey: Self.lastSyncKey) as? Date
        organization = defaults.string(forKey: Self.organizationKey)
        drafts = operations.all()
        makeAppClients()
    }

    private static let lastSyncKey = "ExecutorLastAppSync"
    private static let organizationKey = "ExecutorAppsOrganization"

    /// One apps client per account: it remembers the organization.
    private func makeAppClients() {
        let apps = ExecutorAppsClient(client: ApprovingToolCaller(base: client, approve: approver))
        let log = OrbitLog(source: .app, category: "executor")
        appSyncer = OrbitAppSyncer(apps: apps, store: appStore, traits: traits, log: { log.info($0) })
        publisher = OrbitPublisher(apps: apps, syncer: appSyncer, operations: operations, download: OrbitPublisher.downloader(http))
    }

    private static func connection(for credential: ExecutorCredential?) -> Connection {
        switch credential {
        case .oauth?: .oauth
        case .personalToken?: .personalToken
        case nil: .disconnected
        }
    }

    /// The installed app built by a coding agent, or one whose edits need one (server tools, own files).
    func needsAgent(_ orbitID: String) -> Bool {
        traits.load()[orbitID]?.needsT3 == true || appStore.current(orbitID)?.metadata.build != nil
    }

    /// The Executor app slug of an installed app.
    func slug(of orbitID: String) -> String? {
        appStore.current(orbitID)?.install.slug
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
        discovery = ExecutorDiscovery()
        accountsChecked = false
        detectionFailure = nil
        discoveryStore.save(nil)
        agentChecks = [:]
        lastError = nil
    }

    private func connected() async {
        await session.reset()
        makeAppClients()
        connection = Self.connection(for: await auth.credential())
        needsSignIn = false
        lastError = nil
        discovery = ExecutorDiscovery()
        discoveryStore.save(nil)
        await refreshAccount()
        await detect()
        await retryCleanups()
        await sync()
    }

    func refreshAccount() async {
        guard isConnected else { return }
        do {
            let authorization = try await auth.authorization()
            let (data, response) = try await ExecutorHTTP.send(ExecutorDiscoveryParser.whoamiRequest(token: authorization.token), with: http)
            guard response.statusCode == 200, let json = try? JSONValue.decode(data) else { return }
            account = ExecutorAccount(json: json)
            if let slug = ExecutorDiscoveryParser.organizationSlug(fromWhoami: json), slug != discovery.organizationSlug {
                discovery.organizationSlug = slug
                discoveryStore.save(discovery)
            }
        } catch {
            report(error)
        }
    }

    // MARK: Discovery

    /// Lists each coding agent's accounts the grant can use, keeping the chosen one if it is still there, and
    /// OpenCode's session tools. An agent without an account takes no builds.
    func detect() async {
        if let detection { return await detection.value }
        guard isConnected else { return }
        let task = Task { await performDetect() }
        detection = task
        isDetecting = true
        await task.value
        detection = nil
        isDetecting = false
    }

    private func performDetect() async {
        var failure: (any Error)?
        for agent in CodingAgent.allCases {
            do {
                let result = try await browser.search(ExecutorDiscoveryParser.searchInput(agent))
                discovery.setAccounts(ExecutorDiscoveryParser.accounts(fromSearch: result, agent: agent), for: agent)
                if agent == .openCode { discovery.openCodeTools = OpenCodeRequest.tools(fromSearch: result) }
            } catch {
                failure = failure ?? error
                report(error)
            }
        }
        discoveryStore.save(discovery)
        if let failure, discovery.accountID(codingAgent) == nil {
            detectionError = failure
            detectionFailure = Self.message(for: failure)
        } else {
            accountsChecked = true
            detectionError = nil
            detectionFailure = nil
        }
    }

    func selectAccount(_ id: String, for agent: CodingAgent) {
        discovery.selectAccount(id, for: agent)
        discoveryStore.save(discovery)
        agentChecks[agent] = nil
    }

    /// "Test connection": detects again, then makes one cheap read through the agent's app.
    func testAgent(_ agent: CodingAgent) async {
        agentChecks[agent] = .testing
        await detect()
        do {
            let accountID = try await agentAccountID(agent)
            switch agent {
            case .t3Code:
                _ = try ExecutorClient.mcpToolValue(try await performAgent(ExecutorConfig.Tool.t3ThreadList,
                                                                           input: T3AppBuildRequest.testInput(accountID: accountID)))
            case .openCode:
                let tools = try openCodeTools()
                _ = try ExecutorClient.mcpToolValue(try await performAgent(tools.status, input: OpenCodeRequest.statusInput(accountID: accountID)))
            }
            agentChecks[agent] = .works
            if agent == codingAgent { agentPausedUntil = nil }
        } catch {
            agentChecks[agent] = .failed(Self.message(for: error))
        }
    }

    /// The account for the next call; detects first when this install has none yet.
    private func agentAccountID(_ agent: CodingAgent) async throws -> String {
        if !discovery.isReady(agent) { await detect() }
        guard discovery.isReady(agent), let id = discovery.accountID(agent) else {
            throw detectionError ?? ExecutorError.agentNotLinked(agent)
        }
        return id
    }

    private func openCodeTools() throws -> OpenCodeTools {
        guard let tools = discovery.openCodeTools else { throw ExecutorError.agentNotLinked(.openCode) }
        return tools
    }

    private func report(_ error: any Error, prefix: String? = nil) {
        if error as? ExecutorError == .unauthorized {
            needsSignIn = true
        }
        lastError = [prefix, Self.message(for: error)].compactMap { $0 }.joined(separator: " ")
        OrbitLog(source: .app, category: "executor").error(String(describing: error))
    }

    // MARK: Apps

    /// Installs what changed in Executor, removes what is gone there, then resumes the publishes still waiting.
    func sync() async {
        guard isConnected else { return }
        runningSyncs += 1
        defer { runningSyncs -= 1 }
        do {
            var report = try await appSyncer.sync()
            organization = try await appSyncer.apps.organization()
            report.published = await publisher.resumeAll()
            lastReport = report
            lastSync = .now
            defaults.set(lastSync, forKey: Self.lastSyncKey)
            lastError = report.failed.isEmpty ? nil
                : "Not synced, retried next time: " + report.failed.map { "\($0.name) (\($0.reason))" }.joined(separator: ", ")
            if report.changedApps { miniAppsChanged() }
        } catch {
            report(error)
        }
        drafts = operations.all()
    }

    /// On launch and foreground: at most once a minute.
    func syncIfStale() async {
        if let lastSync, Date.now.timeIntervalSince(lastSync) < 60 { return }
        await sync()
    }

    /// Publishes a new app (`base` nil) or an edit of the installed `base` and returns the installed manifest.
    /// Offline it keeps a draft and throws `OrbitPublishError.pending`; the next sync publishes it.
    /// `baseVersion` is the deployment the edit started from; a newer one in Executor makes it a conflict.
    func publish(_ manifest: MiniAppManifest, base: MiniAppManifest?, baseVersion: OrbitEditBase? = nil) async throws -> MiniAppManifest {
        defer { drafts = operations.all() }
        guard isConnected else {
            try publisher.saveDraft(manifest, orbitID: base?.id, base: baseVersion, organization: organization)
            throw OrbitPublishError.pending(ExecutorError.notConnected.localizedDescription)
        }
        let installed = if let base {
            try await publisher.publishEdit(manifest, orbitID: base.id, base: baseVersion)
        } else {
            try await publisher.publishNew(manifest)
        }
        miniAppsChanged()
        return installed.manifest
    }

    func retryDraft(_ id: UUID) async throws {
        defer { drafts = operations.all() }
        _ = try await publisher.retry(id)
        miniAppsChanged()
    }

    /// Saved without knowing the organization: published only by "Speichern", which binds it to the current one.
    func isUnbound(_ draft: OrbitPublishOperation) -> Bool {
        draft.organization == nil
    }

    /// Saved while signed in to another organization: shown with Discard only.
    func isFromOtherAccount(_ draft: OrbitPublishOperation) -> Bool {
        guard let mine = organization, let theirs = draft.organization else { return false }
        return mine != theirs
    }

    func discardDraft(_ id: UUID) {
        publisher.discard(id)
        drafts = operations.all()
    }

    /// Deletes the app in Executor for good, then on this phone. Online only.
    func delete(id: String) async throws {
        guard isConnected else { throw ExecutorError.notConnected }
        do {
            try await appSyncer.remove(orbitID: id)
        } catch ExecutorError.unauthorized {
            needsSignIn = true
            throw ExecutorError.unauthorized
        }
        miniAppsChanged()
    }

    /// The app's versions in Executor, newest first. Online only.
    func versions(of id: String) async throws -> [ExecutorAppVersion] {
        guard isConnected else { throw ExecutorError.notConnected }
        guard let installed = appStore.current(id) else { return [] }
        return try await appSyncer.apps.versions(app: installed.install.executorAppID)
    }

    /// The deployment the phone runs.
    /// The installed deployment and its source commit, the base of an edit queued now.
    func editBase(of id: String) -> OrbitEditBase? {
        appStore.current(id).map { OrbitEditBase(deployment: $0.install.deploymentID, sourceCommit: $0.install.sourceCommit) }
    }

    func installedVersion(of id: String) -> String? {
        appStore.current(id)?.install.deploymentID
    }

    /// Makes an earlier version active again if the installed one still is, then installs it.
    func rollback(_ id: String, to version: String) async throws {
        guard isConnected else { throw ExecutorError.notConnected }
        guard let installed = appStore.current(id) else { return }
        let app = try await appSyncer.apps.activate(app: installed.install.executorAppID, version: version,
                                                    expectedVersion: installed.install.deploymentID)
        let syncer: OrbitAppSyncer = appSyncer
        _ = try await syncer.serialized { try await syncer.install(app, version: version) }
        miniAppsChanged()
    }

    /// The installed app a coding agent build published, by the full build UUID in `orbit.json`'s `package.build`.
    func appID(builtBy build: String) -> String? {
        appStore.installedIDs().first { appStore.current($0)?.metadata.build?.lowercased() == build.lowercased() }
    }

    // MARK: Coding agent app builds

    /// Builds may go to the chosen agent: Executor is connected, the agent is linked (or still being looked up, as
    /// after a fresh sign-in) and it did not just fail.
    var canBuildWithAgent: Bool {
        isConnected && (discovery.isReady(codingAgent) || isDetecting) && (agentPausedUntil.map { $0 < .now } ?? true)
    }

    /// Creates a project-less T3 Code thread, which starts with the prompt, or an OpenCode session, which
    /// `startAppBuild` prompts once the build saved it.
    func createAppBuild(instruction: String, app: MiniAppManifest?, source: String, requestID: UUID) async throws -> AgentTask {
        let agent = codingAgent
        return try await pausingAgentOnFailure {
            let accountID = try await agentAccountID(agent)
            let title = AgentBuildPrompt.title(instruction: instruction, app: app)
            switch agent {
            case .t3Code:
                let message = buildPrompt(instruction: instruction, app: app, source: source)
                let value = try await performAgent(ExecutorConfig.Tool.t3ThreadLaunch, input: T3AppBuildRequest.launchInput(
                    title: title, message: message, accountID: accountID, clientRequestID: requestID))
                return try T3AppBuildRequest.task(fromLaunch: value, title: title, accountID: accountID, now: .now)
            case .openCode:
                let tools = try openCodeTools()
                let value = try await performAgent(tools.create, input: OpenCodeRequest.createInput(
                    title: title, buildID: requestID, tools: tools, accountID: accountID))
                return try OpenCodeRequest.task(fromCreate: value, title: title, accountID: accountID, now: .now)
            }
        }
    }

    /// Prompts a `created` OpenCode session; anything else is already running.
    func startAppBuild(_ task: AgentTask, instruction: String, app: MiniAppManifest?, source: String) async throws -> AgentTask {
        guard task.status == AgentTask.created else { return task }
        return try await pausingAgentOnFailure {
            let tools = try openCodeTools()
            let accountID = try await accountID(of: task)
            _ = try ExecutorClient.mcpToolValue(try await performAgent(tools.prompt, input: OpenCodeRequest.promptInput(
                sessionID: task.threadID, message: buildPrompt(instruction: instruction, app: app, source: source),
                tools: tools, accountID: accountID)))
            var started = task
            started.status = "running"
            return started
        }
    }

    private func buildPrompt(instruction: String, app: MiniAppManifest?, source: String) -> String {
        AgentBuildPrompt.prompt(instruction: instruction, app: app, slug: app.flatMap { slug(of: $0.id) }, source: source)
    }

    /// A failure that is not a dropped connection keeps builds in Orbit for a while.
    private func pausingAgentOnFailure(_ work: () async throws -> AgentTask) async throws -> AgentTask {
        do {
            let task = try await work()
            agentPausedUntil = nil
            return task
        } catch {
            if !(error is CancellationError), !TransientFailure.isTransient(error) { agentPausedUntil = .now.addingTimeInterval(10 * 60) }
            throw error
        }
    }

    /// The account the task was launched with; tasks saved before it was recorded use the current one.
    private func accountID(of task: AgentTask) async throws -> String {
        if let id = task.accountID { return id }
        return try await agentAccountID(task.codingAgent)
    }

    func refreshAppBuild(_ task: AgentTask) async throws -> AgentTask {
        let accountID = try await accountID(of: task)
        switch task.codingAgent {
        case .t3Code:
            let input = T3AppBuildRequest.readInput(threadID: task.threadID, accountID: accountID)
            return try T3AppBuildRequest.update(task, fromRead: try await performAgent(ExecutorConfig.Tool.t3ThreadRead, input: input))
        case .openCode:
            let value = try await performAgent(try openCodeTools().status, input: OpenCodeRequest.statusInput(accountID: accountID))
            return try OpenCodeRequest.update(task, fromStatus: value)
        }
    }

    /// Saves the cleanup of a build that ended before it returns, then tries it; `retryCleanups` sends what is left.
    func endAppBuild(_ task: AgentTask, stop: Bool, reason: String?) {
        var pending = cleanupStore.load().filter { $0.task.threadID != task.threadID }
        pending.append(AgentCleanup(task: task, stop: stop, reason: reason))
        cleanupStore.save(pending)
        Task { await retryCleanups() }
    }

    /// Stops and archives or deletes what ended builds left, while connected. A cleanup stays saved until every
    /// step went through or its thread or session is gone. One run at a time; a run
    /// also takes the cleanups saved while it ran.
    func retryCleanups() async {
        if let cleanupRun { return await cleanupRun.value }
        guard isConnected else { return }
        let run = Task { await performCleanups() }
        cleanupRun = run
        await run.value
        cleanupRun = nil
    }

    private func performCleanups() async {
        var tried: Set<String> = []
        while let cleanup = cleanupStore.load().first(where: { !tried.contains($0.task.threadID) }) {
            tried.insert(cleanup.task.threadID)
            let remaining = await perform(cleanup)
            var pending = cleanupStore.load().filter { $0.task.threadID != cleanup.task.threadID }
            if let remaining { pending.append(remaining) }
            cleanupStore.save(pending)
        }
    }

    /// What is left of the cleanup: nil when done, the archive or delete alone once the stop went through. A refused
    /// stop counts as done only when the agent then reports the thread or session as no longer running.
    private func perform(_ cleanup: AgentCleanup) async -> AgentCleanup? {
        let task = cleanup.task
        var cleanup = cleanup
        do {
            let accountID = try await accountID(of: task)
            let stopPath: String?
            let stopInput: JSONValue
            let endPath: String
            let endInput: JSONValue
            switch task.codingAgent {
            case .t3Code:
                stopPath = ExecutorConfig.Tool.t3ThreadInterrupt
                stopInput = T3AppBuildRequest.interruptInput(threadID: task.threadID, accountID: accountID, reason: cleanup.reason)
                endPath = ExecutorConfig.Tool.t3ThreadOrganize
                endInput = T3AppBuildRequest.archiveInput(threadID: task.threadID, accountID: accountID)
            case .openCode:
                let tools = try openCodeTools()
                stopPath = tools.abort
                stopInput = OpenCodeRequest.sessionInput(sessionID: task.threadID, tools: tools, accountID: accountID)
                endPath = tools.delete
                endInput = stopInput
            }
            if cleanup.stop, let stopPath {
                do {
                    _ = try ExecutorClient.mcpToolValue(try await performAgent(stopPath, input: stopInput))
                } catch ExecutorError.toolFailed(let message) where !Self.isGone(ExecutorError.toolFailed(message)) {
                    guard BuildQueue.threadOutcome(try await refreshAppBuild(task).status) != .running else {
                        throw ExecutorError.toolFailed(message)
                    }
                }
                cleanup.stop = false
                cleanupStore.save(cleanupStore.load().map { $0.task.threadID == task.threadID ? cleanup : $0 })
            }
            _ = try ExecutorClient.mcpToolValue(try await performAgent(endPath, input: endInput))
            return nil
        } catch where Self.isGone(error) {
            return nil
        } catch {
            OrbitLog(source: .app, category: "executor").error("Cleaning up \(task.codingAgent.title) \(task.codingAgent.taskNoun) failed: \(error)")
            return cleanup
        }
    }

    /// The thread or session itself no longer exists (T3 Code `thread_not_found`, OpenCode `SessionNotFoundError`);
    /// other 404s, such as an unknown account or tool, are not that.
    nonisolated static func isGone(_ error: any Error) -> Bool {
        let text = message(for: error)
        return text.contains("thread_not_found") || text.contains("SessionNotFoundError")
    }

    private func performAgent(_ path: String, input: JSONValue) async throws -> JSONValue {
        guard isConnected else { throw ExecutorError.notConnected }
        do {
            return try await client.perform(path, input: input, approve: approver)
        } catch ExecutorError.unauthorized {
            needsSignIn = true
            throw ExecutorError.unauthorized
        }
    }

    // MARK: Chat

    /// The chat's Executor tools while Orbit is connected; nil otherwise, so the chat offers none.
    /// The token stays inside the MCP session: the chat only sees tool paths and results.
    func chatTools() -> ExecutorChatTools? {
        guard isConnected else { return nil }
        return ExecutorChatTools(caller: client, browser: browser, approve: approver)
    }

    /// Executor's search for a web app's prompt while Orbit is connected; it never calls a tool.
    func toolSearch() -> (any ExecutorBrowsing)? {
        isConnected ? browser : nil
    }

    /// A web app's `orbit.executor` while Orbit is connected; its approval pauses show the same alert as the chat's.
    func webExecutor() -> WebExecutor? {
        guard isConnected else { return nil }
        return WebExecutor(caller: client, browser: browser, approve: approver)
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

/// A thread or session an ended build left: stop it if `stop`, then archive or delete it.
struct AgentCleanup: Codable, Equatable, Sendable {
    var task: AgentTask
    var stop: Bool
    var reason: String?
}

/// The cleanups not done yet, in app defaults (no secrets).
struct AgentCleanupStore {
    var defaults: UserDefaults = .standard
    private static let key = "AgentCleanups"

    func load() -> [AgentCleanup] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([AgentCleanup].self, from: $0) } ?? []
    }

    func save(_ cleanups: [AgentCleanup]) {
        defaults.set(try? JSONEncoder().encode(cleanups), forKey: Self.key)
    }
}

/// The result of "Test connection" for one coding agent.
enum AgentCheck: Equatable, Sendable {
    case testing, works
    case failed(String)
}
