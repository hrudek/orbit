import Foundation
import Testing

/// Tool calls and `search` in one fake, as the real client offers both.
final class FakeExecutorBrowser: ExecutorToolCalling, ExecutorBrowsing, @unchecked Sendable {
    let executor: FakeExecutor
    let browser = FakeBrowser()

    init(_ results: [ExecutorToolResult], search: JSONValue) {
        executor = FakeExecutor(results)
        browser.result = search
    }

    func call(_ path: String, input: JSONValue) async throws -> ExecutorToolResult { try await executor.call(path, input: input) }
    func resume(_ approval: ExecutorApproval, decision: ExecutorApproval.Decision) async throws -> ExecutorToolResult {
        try await executor.resume(approval, decision: decision)
    }
    func search(_ input: JSONValue) async throws -> JSONValue { try await browser.search(input) }
    func describe(_ paths: [String]) async throws -> JSONValue { try await browser.describe(paths) }
}

@Suite("Executor discovery")
struct ExecutorDiscoveryTests {
    /// The shape of Executor's `search`; one answer serves both agents' searches.
    static func search(accounts: String?, openCode: String? = nil, openCodeTools: [String] = []) -> JSONValue {
        var namespaces: [JSONValue] = []
        if let accounts { namespaces.append(["path": #"tools["t3-code"]"#, "app": "T3 Code", "accounts": .string(accounts)]) }
        if let openCode { namespaces.append(["path": "tools.opencode", "app": "OpenCode", "accounts": .string(openCode)]) }
        let items = openCodeTools.map { name -> JSONValue in
            ["path": .string("tools.opencode." + name),
             "input": "{ accountId: string, input: { path: { sessionID: string }, body?: { text: string } } }"]
        }
        return ["items": .array(items), "namespaces": .array(namespaces), "next": .null]
    }

    /// OpenCode 2.5.1's operation ids, from its `/openapi.json`.
    static let openCodeTools = ["session.create", "session.prompt", "session.active", "session.remove", "session.interrupt",
                                "session.message.list", "experimental.push.session.remove"]

    @Test func readsTheOrganizationSlugFromWhoami() throws {
        let whoami = try JSONValue.decode(Data(#"{"organization":{"id":"o1","slug":"acme","name":"Dev"},"mode":"automatic"}"#.utf8))
        #expect(ExecutorDiscoveryParser.organizationSlug(fromWhoami: whoami) == "acme")
        #expect(ExecutorDiscoveryParser.organizationSlug(fromWhoami: ["mode": "automatic"]) == nil)
        #expect(ExecutorConfig.personalTokenMCPURL(organization: "acme") == URL(string: "https://mcp.executor.sh/org/acme/mcp")!)
    }

    @Test func readsEachAgentsAccountsFromSearch() {
        let search = Self.search(accounts: "service: acc_a (devbox) | acc_b (laptop)", openCode: "service: acc_o")
        #expect(ExecutorDiscoveryParser.accounts(fromSearch: search, agent: .t3Code)
                == [AgentAccount(id: "acc_a", label: "devbox"), AgentAccount(id: "acc_b", label: "laptop")])
        #expect(ExecutorDiscoveryParser.accounts(fromSearch: search, agent: .openCode) == [AgentAccount(id: "acc_o", label: "acc_o")])
        let other: JSONValue = ["namespaces": [["path": "tools.gmail", "accounts": "gmail: acc_g (me)"]]]
        #expect(ExecutorDiscoveryParser.accounts(fromSearch: other, agent: .t3Code).isEmpty)
    }

    @Test func findsOpenCodesSessionToolsByName() throws {
        let tools = try #require(OpenCodeRequest.tools(fromSearch: Self.search(accounts: nil, openCodeTools: Self.openCodeTools)))
        #expect(tools == OpenCodeTools(create: "tools.opencode.session.create", prompt: "tools.opencode.session.prompt",
                                       status: "tools.opencode.session.active", delete: "tools.opencode.session.remove",
                                       abort: "tools.opencode.session.interrupt", sessionKey: "sessionID", promptParts: false))
        let older = try #require(OpenCodeRequest.tools(fromSearch: Self.search(accounts: nil, openCodeTools: [
            "session.create", "session.prompt_async", "session.status", "session.delete", "session.abort",
        ])))
        #expect([older.prompt, older.status, older.delete] == ["tools.opencode.session.prompt_async", "tools.opencode.session.status",
                                                               "tools.opencode.session.delete"])
        #expect(OpenCodeRequest.tools(fromSearch: Self.search(accounts: nil, openCodeTools: ["session.create", "session.prompt"])) == nil)
    }

    @Test func storesTheDiscoveryAndTheAgentChoiceInDefaults() {
        let defaults = UserDefaults(suiteName: "discovery-\(UUID())")!
        let store = ExecutorDiscoveryStore(defaults: defaults)
        #expect(store.load() == ExecutorDiscovery())
        let found = ExecutorDiscovery(organizationSlug: "acme", t3Accounts: [AgentAccount(id: "acc_a", label: "devbox")], t3AccountID: "acc_a")
        store.save(found)
        #expect(store.load() == found)
        let agents = CodingAgentStore(defaults: defaults)
        #expect(agents.load() == .t3Code)
        agents.save(.openCode)
        #expect(agents.load() == .openCode)
    }

    @MainActor static func service(_ client: FakeExecutorBrowser,
                                   defaults: UserDefaults = UserDefaults(suiteName: "discovery-\(UUID())")!) -> ExecutorService {
        return ExecutorService(store: FakeCredentialStore(.personalToken("t", organization: "acme")), client: client,
                               appStore: OrbitAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "apps-\(UUID())"),
                                                         manifests: MiniAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "m-\(UUID())"))),
                               traits: OrbitAppTraitsStore(url: FileManager.default.temporaryDirectory.appending(path: "traits-\(UUID()).json")),
                               operations: OrbitPublishStore(directory: FileManager.default.temporaryDirectory.appending(path: "ops-\(UUID())")),
                               defaults: defaults, clientVersion: "1")
    }

    @MainActor @Test func aT3BuildStartsWithoutAProjectAndItsThreadIsArchived() async throws {
        let launched: JSONValue = ["structuredContent": ["threadId": "th-1", "status": "queued"]]
        let client = FakeExecutorBrowser([.value(launched), .value(["structuredContent": [:]])],
                                         search: Self.search(accounts: "service: acc_a (devbox) | acc_b (laptop)"))
        let defaults = UserDefaults(suiteName: "discovery-\(UUID())")!
        let service = Self.service(client, defaults: defaults)
        await service.detect()
        #expect(service.canBuildWithAgent)
        let task = try await service.createAppBuild(instruction: "a quiz", app: nil, source: "b1", requestID: UUID())
        let launch = try #require(client.executor.calls.last)
        #expect(launch.path == ExecutorConfig.Tool.t3ThreadLaunch)
        #expect(launch.input["accountId"] == "acc_a")
        #expect(launch.input["input"]?["scratch"] == true)
        #expect(launch.input["input"]?["projectId"] == nil)
        #expect(launch.input["input"]?["message"]?.string?.contains(#"skills({ app: "orbit", name: "orbit-app" })"#) == true)
        #expect(task.codingAgent == .t3Code)
        // Another account chosen meanwhile: the cleanup still uses the one the thread was launched with.
        service.selectAccount("acc_b", for: .t3Code)
        await service.endAppBuild(task, stop: false, reason: nil)
        let archive = try #require(client.executor.calls.last)
        #expect(archive.path == ExecutorConfig.Tool.t3ThreadOrganize)
        #expect(archive.input == ["accountId": "acc_a", "input": ["threadId": "th-1", "action": "archive"]])
        #expect(AgentCleanupStore(defaults: defaults).load().isEmpty)
    }

    @MainActor @Test func aCleanupThatFailsIsKeptAndRetried() async throws {
        let launched: JSONValue = ["structuredContent": ["threadId": "th-1", "status": "queued"]]
        let done: ExecutorToolResult = .value(["structuredContent": [:]])
        let client = FakeExecutorBrowser([.value(launched), done, done, done], search: Self.search(accounts: "service: acc_a (devbox)"))
        let defaults = UserDefaults(suiteName: "discovery-\(UUID())")!
        let service = Self.service(client, defaults: defaults)
        await service.detect()
        let task = try await service.createAppBuild(instruction: "a quiz", app: nil, source: "b1", requestID: UUID())
        client.executor.failures[ExecutorConfig.Tool.t3ThreadOrganize] = .network("offline")
        await service.endAppBuild(task, stop: true, reason: nil)
        let pending = AgentCleanupStore(defaults: defaults)
        #expect(pending.load() == [AgentCleanup(task: task, stop: true, reason: nil)])
        client.executor.failures[ExecutorConfig.Tool.t3ThreadOrganize] = nil
        await service.retryCleanups()
        #expect(pending.load().isEmpty)
        #expect(client.executor.calls.suffix(2).map(\.path) == [ExecutorConfig.Tool.t3ThreadInterrupt, ExecutorConfig.Tool.t3ThreadOrganize])
    }

    @MainActor @Test func anOpenCodeBuildCreatesThenPromptsASessionThatIsDeletedAfterwards() async throws {
        // OpenCode 2.5.1 answers: `{data: Session}`, the queued message, `{data: {id: {type: "running"}}}`, 204.
        let client = FakeExecutorBrowser([.value(["data": ["id": "ses_1", "title": "t"]]), .value(["data": ["id": "msg_1"]]),
                                          .value(["data": ["ses_1": ["type": "running"]]]), .value(.null)],
                                         search: Self.search(accounts: "service: acc_a (devbox)", openCode: "service: acc_o (server)",
                                                             openCodeTools: Self.openCodeTools))
        let service = Self.service(client)
        service.codingAgent = .openCode
        await service.detect()
        #expect(service.canBuildWithAgent)
        let created = try await service.createAppBuild(instruction: "a quiz", app: nil, source: "b1", requestID: UUID())
        #expect(created == AgentTask(threadID: "ses_1", title: "Orbit app: a quiz", link: nil, status: AgentTask.created,
                                     createdAt: created.createdAt, agent: .openCode, accountID: "acc_o"))
        var task = try await service.startAppBuild(created, instruction: "a quiz", app: nil, source: "b1")
        let prompt = client.executor.calls[1]
        #expect(prompt.path == "tools.opencode.session.prompt")
        #expect(prompt.input["accountId"] == "acc_o")
        #expect(prompt.input["input"]?["path"] == ["sessionID": "ses_1"])
        #expect(prompt.input["input"]?["body"]?["text"]?.string?.contains("orbit-app") == true)
        task = try await service.refreshAppBuild(task)
        #expect(task.status == "running")
        await service.endAppBuild(task, stop: false, reason: nil)
        #expect(client.executor.calls.last?.path == "tools.opencode.session.remove")
        #expect(client.executor.calls.last?.input["input"] == ["path": ["sessionID": "ses_1"]])
    }

    @MainActor @Test func buildsGoOnlyToTheChosenAgentWhenItIsLinked() async throws {
        let client = FakeExecutorBrowser([], search: Self.search(accounts: "service: acc_a (devbox)", openCode: "service: acc_o"))
        let service = Self.service(client)
        await service.detect()
        #expect(service.canBuildWithAgent)
        service.codingAgent = .openCode
        // An OpenCode app without session tools takes no builds.
        #expect(!service.canBuildWithAgent)
        await #expect(throws: ExecutorError.agentNotLinked(.openCode)) {
            _ = try await service.createAppBuild(instruction: "a quiz", app: nil, source: "", requestID: UUID())
        }
        #expect(client.executor.calls.isEmpty)
    }

    @MainActor @Test func aFailedLookupSaysWhyInsteadOfNoAccount() async throws {
        let client = FakeExecutorBrowser([], search: Self.search(accounts: nil))
        client.browser.error = .network("offline")
        let service = Self.service(client)
        await #expect(throws: ExecutorError.network("offline")) {
            _ = try await service.createAppBuild(instruction: "a quiz", app: nil, source: "", requestID: UUID())
        }
        #expect(!service.accountsChecked)
        #expect(service.detectionFailure == ExecutorError.network("offline").errorDescription)
        client.browser.error = nil
        await #expect(throws: ExecutorError.agentNotLinked(.t3Code)) {
            _ = try await service.createAppBuild(instruction: "a quiz", app: nil, source: "", requestID: UUID())
        }
        #expect(service.accountsChecked)
        #expect(service.detectionFailure == nil)
        await service.disconnect()
        #expect(!service.accountsChecked)
    }

    @MainActor @Test func buildsMayGoToTheAgentWhileTheAccountIsStillLookedUp() async {
        let client = FakeExecutorBrowser([], search: Self.search(accounts: "service: acc_a (devbox)"))
        let gate = Gate()
        client.browser.beforeSearch = { await gate.wait() }
        let service = Self.service(client)
        #expect(!service.canBuildWithAgent)
        let detection = Task { await service.detect() }
        while !service.isDetecting { await Task.yield() }
        #expect(service.canBuildWithAgent)
        await gate.open()
        await detection.value
        #expect(service.canBuildWithAgent)
    }

    @MainActor @Test func aNonRetryableLaunchFailureIsNotSentAgain() async throws {
        let client = FakeExecutorBrowser([], search: Self.search(accounts: "service: acc_a (devbox)"))
        let unavailable = ExecutorError.failed(ExecutorFailure(status: 503, code: "ServiceUnavailable", message: "Down", retryable: false))
        client.executor.failures[ExecutorConfig.Tool.t3ThreadLaunch] = unavailable
        let service = Self.service(client)
        await service.detect()
        await #expect(throws: unavailable) {
            _ = try await service.createAppBuild(instruction: "a quiz", app: nil, source: "", requestID: UUID())
        }
        #expect(client.executor.calls.filter { $0.path == ExecutorConfig.Tool.t3ThreadLaunch }.count == 1)
        #expect(!service.canBuildWithAgent)
    }

    @MainActor @Test func testingAnAgentReadsThroughItsApp() async {
        let client = FakeExecutorBrowser([.value(["structuredContent": ["threads": []]])],
                                         search: Self.search(accounts: "service: acc_a (devbox) | acc_b (laptop)"))
        let service = Self.service(client)
        await service.detect()
        service.selectAccount("acc_b", for: .t3Code)
        await service.testAgent(.t3Code)
        #expect(service.agentChecks[.t3Code] == .works)
        #expect(client.executor.calls.last?.path == ExecutorConfig.Tool.t3ThreadList)
        #expect(client.executor.calls.last?.input == ["accountId": "acc_b", "input": ["limit": 1, "allProjects": true]])
        await service.testAgent(.openCode)
        #expect(service.agentChecks[.openCode] == .failed(ExecutorError.agentNotLinked(.openCode).errorDescription!))
    }
}
