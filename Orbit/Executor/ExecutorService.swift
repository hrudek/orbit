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
/// T3 Code tasks and approval pauses.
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
    private(set) var tasks: [T3Task]
    /// Organization, T3 Code account and Orbit project, found after sign-in.
    private(set) var discovery: ExecutorDiscovery
    private(set) var isDetecting = false
    /// A detection finished since launch, so "no account" is an answer rather than "not looked yet".
    private(set) var accountsChecked = false
    /// Why the last detection failed while no account is known, for Settings › Executor; nil after a success.
    private(set) var detectionFailure: String?
    /// Set once, on the first launch that went to "No project".
    private(set) var scratchNotice: String?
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
    @ObservationIgnored private let taskStore: T3TaskStore
    @ObservationIgnored private let workspaceStore: T3WorkspaceStore
    @ObservationIgnored private let discoveryStore: ExecutorDiscoveryStore
    @ObservationIgnored private var detection: Task<Void, Never>?
    /// Why the last detection failed (e.g. offline), so a launch says that rather than "no T3 Code account".
    @ObservationIgnored private var detectionError: (any Error)?
    /// The running "Orbit Apps" lookup; a second build waits for it instead of creating a second project.
    @ObservationIgnored private var workspaceLookup: Task<(T3Workspace, notice: String?), any Error>?
    /// T3 Code failed to answer: app builds stay in Orbit until then.
    @ObservationIgnored private var t3PausedUntil: Date?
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
        taskStore = T3TaskStore(defaults: defaults)
        workspaceStore = T3WorkspaceStore(defaults: defaults)
        discoveryStore = ExecutorDiscoveryStore(defaults: defaults)
        discovery = discoveryStore.load()
        self.defaults = defaults
        connection = Self.connection(for: try? store.credential())
        lastSync = defaults.object(forKey: Self.lastSyncKey) as? Date
        organization = defaults.string(forKey: Self.organizationKey)
        tasks = taskStore.load()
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

    /// The installed app built by a T3 Code build, or one whose edits need T3 Code (server tools, own files).
    func needsT3(_ orbitID: String) -> Bool {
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
        workspaceStore.save(nil)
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
        workspaceStore.save(nil)
        await refreshAccount()
        await detect()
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

    /// "Re-detect": looks up the organization, the T3 Code accounts and the Orbit project again.
    func redetect() async {
        discovery.projectsChecked = false
        await refreshAccount()
        await detect()
    }

    /// Lists the T3 Code accounts the grant can use, keeps the chosen one if it is still there, else takes the
    /// first, then finds the Orbit project. No account: T3 Code features stay off.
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
        detectionError = nil
        do {
            let accounts = ExecutorDiscoveryParser.t3Accounts(fromSearch: try await browser.search(ExecutorDiscoveryParser.searchInput))
            let chosen = accounts.first { $0.id == discovery.t3AccountID } ?? accounts.first
            if chosen?.id != discovery.t3AccountID { discovery.projectsChecked = false }
            discovery.t3Accounts = accounts
            discovery.t3AccountID = chosen?.id
            if chosen == nil {
                discovery.orbitProjectID = nil
                discovery.orbitProjectTitle = nil
            }
            discoveryStore.save(discovery)
            accountsChecked = true
            detectionFailure = nil
            if chosen != nil, !discovery.projectsChecked { try await detectOrbitProject() }
        } catch {
            if discovery.t3AccountID == nil {
                detectionError = error
                detectionFailure = Self.message(for: error)
            }
            report(error)
        }
    }

    func selectT3Account(_ id: String) async {
        guard id != discovery.t3AccountID, discovery.t3Accounts.contains(where: { $0.id == id }) else { return }
        discovery.t3AccountID = id
        discovery.projectsChecked = false
        discoveryStore.save(discovery)
        workspaceStore.save(nil)
        do { try await detectOrbitProject() } catch { report(error) }
    }

    private func detectOrbitProject() async throws {
        guard let accountID = discovery.t3AccountID else { return }
        let list = try await performT3(ExecutorConfig.Tool.t3ProjectList, input: T3AppBuildRequest.listInput(accountID: accountID))
        let project = try ExecutorDiscoveryParser.orbitProject(fromList: list, repository: ExecutorConfig.repository)
        discovery.orbitProjectID = project?.id
        discovery.orbitProjectTitle = project?.title
        discovery.projectsChecked = true
        discoveryStore.save(discovery)
    }

    /// The account and project for the next launch; detects them first when this install has none yet.
    private func t3Target() async throws -> T3Target {
        let accountID = try await t3AccountID()
        if !discovery.projectsChecked { try await detectOrbitProject() }
        return T3Target(accountID: accountID, orbitProjectID: discovery.orbitProjectID)
    }

    private func t3AccountID() async throws -> String {
        if discovery.t3AccountID == nil { await detect() }
        guard let id = discovery.t3AccountID else { throw detectionError ?? ExecutorError.t3NotLinked }
        return id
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

    /// The installed app a T3 Code build published, by the full build UUID in `orbit.json`'s `package.build`.
    func appID(builtBy build: String) -> String? {
        appStore.installedIDs().first { appStore.current($0)?.metadata.build?.lowercased() == build.lowercased() }
    }

    // MARK: T3 Code

    func sendTask(_ instruction: String, miniApp: MiniAppManifest?) async throws -> T3Task {
        try await launchThread(title: T3TaskRequest.title(instruction: instruction, miniApp: miniApp),
                               message: T3TaskRequest.prompt(instruction: instruction, miniApp: miniApp))
    }

    /// Starts a T3 Code thread in the Orbit project with `message` as its first prompt.
    func launchThread(title: String, message: String) async throws -> T3Task {
        guard isConnected else { throw ExecutorError.notConnected }
        let target = try await t3Target()
        if target.orbitProjectID == nil, discoveryStore.takeScratchNotice() { scratchNotice = ExecutorDiscoveryParser.scratchNotice }
        let value: JSONValue
        do {
            value = try await client.perform(ExecutorConfig.Tool.t3ThreadLaunch,
                                                    input: T3TaskRequest.launchInput(title: title, message: message, target: target,
                                                                                     clientRequestID: UUID()),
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
        guard isConnected, let accountID = discovery.t3AccountID else { return }
        for task in tasks where task.isActive {
            guard let value = try? await client.perform(ExecutorConfig.Tool.t3ThreadRead,
                                                               input: T3TaskRequest.readInput(threadID: task.threadID, accountID: accountID),
                                                               approve: approver),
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

    // MARK: T3 Code app builds

    /// Builds may go to T3 Code: Executor is connected, a T3 Code account is linked (or still being looked up,
    /// as after a fresh sign-in) and T3 Code did not just fail.
    var canBuildWithT3: Bool {
        isConnected && (discovery.t3AccountID != nil || isDetecting) && (t3PausedUntil.map { $0 < .now } ?? true)
    }

    /// Finds or creates the "Orbit Apps" project once and remembers it; falls back to "No project" when T3 Code
    /// cannot create it. The notice tells the owner about the fallback, once.
    func appsWorkspace() async throws -> (T3Workspace, notice: String?) {
        if let saved = workspaceStore.load() { return (saved, nil) }
        if let workspaceLookup { return (try await workspaceLookup.value.0, nil) }
        let lookup = Task { try await lookUpAppsWorkspace() }
        workspaceLookup = lookup
        defer { workspaceLookup = nil }
        return try await lookup.value
    }

    private func lookUpAppsWorkspace() async throws -> (T3Workspace, notice: String?) {
        let accountID = try await t3AccountID()
        let (existing, model) = try T3AppBuildRequest.workspace(fromList: try await performT3(ExecutorConfig.Tool.t3ProjectList,
                                                                                             input: T3AppBuildRequest.listInput(accountID: accountID)))
        if let existing {
            workspaceStore.save(existing)
            return (existing, nil)
        }
        do {
            let value = try await performT3(ExecutorConfig.Tool.t3ProjectCreate, input: T3AppBuildRequest.createInput(accountID: accountID))
            let created = try T3AppBuildRequest.workspace(fromCreate: value, model: model)
            if let projectID = created.projectID, let model {
                // For threads the owner starts there by hand; Orbit's launches pass the model anyway.
                _ = try? await performT3(ExecutorConfig.Tool.t3ProjectUpdate,
                                         input: T3AppBuildRequest.updateModelInput(projectID: projectID, model: model, accountID: accountID))
            }
            workspaceStore.save(created)
            return (created, nil)
        } catch ExecutorError.unauthorized {
            throw ExecutorError.unauthorized
        } catch {
            // Scratch is not saved: the next build tries to create the project again.
            return (T3Workspace(projectID: nil, modelSelection: model),
                    workspaceStore.takeScratchNotice() ? T3AppBuildRequest.scratchNotice : nil)
        }
    }

    /// Starts a T3 Code thread that builds and publishes the app; it also shows under "Aufgaben".
    func launchAppBuild(instruction: String, app: MiniAppManifest?, source: String, requestID: UUID) async throws -> (task: T3Task, notice: String?) {
        do {
            var (workspace, notice) = try await appsWorkspace()
            let accountID = try await t3AccountID()
            let title = T3AppBuildRequest.title(instruction: instruction, app: app)
            let message = T3AppBuildRequest.prompt(instruction: instruction, app: app, slug: app.flatMap { slug(of: $0.id) },
                                                   source: source)
            let value: JSONValue
            do {
                value = try await performT3(ExecutorConfig.Tool.t3ThreadLaunch, input: T3AppBuildRequest.launchInput(
                    workspace: workspace, title: title, message: message, accountID: accountID, clientRequestID: requestID))
            } catch let error as ExecutorError where !workspace.isScratch && !TransientFailure.isTransient(error) {
                // Executor marks every failure retryable false; a lookup is no repeat, but an outage gets none.
                guard error.toolMessage != nil, (error.failure?.status ?? 0) < 500 else { throw error }
                // The remembered project may be gone: look it up again once.
                workspaceStore.save(nil)
                (workspace, notice) = try await appsWorkspace()
                value = try await performT3(ExecutorConfig.Tool.t3ThreadLaunch, input: T3AppBuildRequest.launchInput(
                    workspace: workspace, title: title, message: message, accountID: accountID, clientRequestID: requestID))
            }
            let task = try T3TaskRequest.task(fromLaunch: value, title: title, now: .now)
            tasks.removeAll { $0.threadID == task.threadID }
            tasks.insert(task, at: 0)
            taskStore.save(tasks)
            t3PausedUntil = nil
            return (task, notice)
        } catch {
            // A dropped connection says nothing about T3 Code; the build retries it.
            if !(error is CancellationError), !TransientFailure.isTransient(error) { t3PausedUntil = .now.addingTimeInterval(10 * 60) }
            throw error
        }
    }

    func refreshAppBuild(_ task: T3Task) async throws -> T3Task {
        let input = T3TaskRequest.readInput(threadID: task.threadID, accountID: try await t3AccountID())
        let updated = try T3TaskRequest.update(task, fromRead: try await performT3(ExecutorConfig.Tool.t3ThreadRead, input: input))
        if let index = tasks.firstIndex(where: { $0.threadID == task.threadID }) {
            tasks[index] = updated
            taskStore.save(tasks)
        }
        return updated
    }

    func stopAppBuild(_ task: T3Task, reason: String?) async {
        guard let accountID = discovery.t3AccountID else { return }
        let input = T3AppBuildRequest.interruptInput(threadID: task.threadID, accountID: accountID, reason: reason)
        _ = try? await performT3(ExecutorConfig.Tool.t3ThreadInterrupt, input: input)
    }

    private func performT3(_ path: String, input: JSONValue) async throws -> JSONValue {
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
