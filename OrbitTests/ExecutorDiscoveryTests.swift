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
    /// The shapes Executor's `search` and T3 Code's `t3_project_list` answer with.
    static func search(accounts: String?) -> JSONValue {
        var namespace: [String: JSONValue] = ["path": #"tools["t3-code"]"#, "app": "T3 Code"]
        if let accounts { namespace["accounts"] = .string(accounts) }
        return ["items": [], "namespaces": [.object(namespace)], "next": .null]
    }

    static func project(_ id: String, _ title: String, repository: String? = nil, origin: String? = nil,
                        archived: Bool = false) -> JSONValue {
        var identity: JSONValue = .null
        if let repository {
            var fields: [String: JSONValue] = ["canonicalKey": .string(repository)]
            if let origin { fields["origin"] = ["canonicalKey": .string(origin)] }
            identity = .object(fields)
        }
        return ["id": .string(id), "title": .string(title), "repositoryIdentity": identity, "deletedAt": .null,
                "archivedAt": archived ? "2026-12-01T00:00:00.000Z" : .null]
    }

    static func list(_ projects: [JSONValue]) -> JSONValue {
        ["content": [], "structuredContent": ["projects": .array(projects), "nextCursor": .null], "isError": false]
    }

    @Test func readsTheOrganizationSlugFromWhoami() throws {
        let whoami = try JSONValue.decode(Data(#"{"organization":{"id":"o1","slug":"acme","name":"Dev"},"mode":"automatic"}"#.utf8))
        #expect(ExecutorDiscoveryParser.organizationSlug(fromWhoami: whoami) == "acme")
        #expect(ExecutorDiscoveryParser.organizationSlug(fromWhoami: ["mode": "automatic"]) == nil)
        #expect(ExecutorConfig.personalTokenMCPURL(organization: "acme") == URL(string: "https://mcp.executor.sh/org/acme/mcp")!)
    }

    @Test func readsTheT3AccountsFromSearch() {
        #expect(ExecutorDiscoveryParser.t3Accounts(fromSearch: Self.search(accounts: "service: acc_29545390-78df (devbox)"))
                == [T3Account(id: "acc_29545390-78df", label: "devbox")])
        #expect(ExecutorDiscoveryParser.t3Accounts(fromSearch: Self.search(accounts: "service: acc_a (devbox) | acc_b (laptop)"))
                == [T3Account(id: "acc_a", label: "devbox"), T3Account(id: "acc_b", label: "laptop")])
        #expect(ExecutorDiscoveryParser.t3Accounts(fromSearch: Self.search(accounts: "service: acc_a")) == [T3Account(id: "acc_a", label: "acc_a")])
    }

    @Test func withoutT3CodeThereIsNoAccount() {
        #expect(ExecutorDiscoveryParser.t3Accounts(fromSearch: Self.search(accounts: nil)).isEmpty)
        #expect(ExecutorDiscoveryParser.t3Accounts(fromSearch: ["items": [], "namespaces": []]).isEmpty)
        let other: JSONValue = ["namespaces": [["path": "tools.gmail", "accounts": "gmail: acc_g (me)"]]]
        #expect(ExecutorDiscoveryParser.t3Accounts(fromSearch: other).isEmpty)
    }

    @Test func findsTheOrbitProjectByRepositoryFirst() throws {
        let list = Self.list([
            Self.project("p0", "Orbit", repository: "github.com/someone/other"),
            Self.project("p1", "My Orbit", repository: "github.com/acme/orbit"),
        ])
        #expect(try ExecutorDiscoveryParser.orbitProject(fromList: list, repository: "Acme/Orbit")?.id == "p1")
        let upstream = Self.list([Self.project("p2", "Fork", repository: "github.com/hrudek/orbit", origin: "github.com/acme/orbit")])
        #expect(try ExecutorDiscoveryParser.orbitProject(fromList: upstream, repository: "acme/orbit")?.id == "p2")
    }

    @Test func fallsBackToTheTitleThenToNoProject() throws {
        let list = Self.list([Self.project("p1", "Orbit", archived: true), Self.project("p2", "Orbit"), Self.project("s", "No project")])
        #expect(try ExecutorDiscoveryParser.orbitProject(fromList: list, repository: "acme/orbit")?.id == "p2")
        #expect(try ExecutorDiscoveryParser.orbitProject(fromList: list, repository: nil)?.id == "p2")
        #expect(try ExecutorDiscoveryParser.orbitProject(fromList: Self.list([Self.project("s", "No project")]), repository: "acme/orbit") == nil)
        #expect(throws: ExecutorError.self) { try ExecutorDiscoveryParser.orbitProject(fromList: ["structuredContent": [:]], repository: nil) }
    }

    @Test func storesTheDiscoveryInDefaults() {
        let store = ExecutorDiscoveryStore(defaults: UserDefaults(suiteName: "discovery-\(UUID())")!)
        #expect(store.load() == ExecutorDiscovery())
        let found = ExecutorDiscovery(organizationSlug: "acme", t3Accounts: [T3Account(id: "acc_a", label: "devbox")], t3AccountID: "acc_a",
                                      orbitProjectID: "p1", orbitProjectTitle: "Orbit", projectsChecked: true)
        store.save(found)
        #expect(store.load() == found)
        #expect(store.takeScratchNotice())
        #expect(!store.takeScratchNotice())
    }

    @MainActor static func service(_ client: FakeExecutorBrowser) -> ExecutorService {
        return ExecutorService(store: FakeCredentialStore(.personalToken("t", organization: "acme")), client: client,
                               appStore: OrbitAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "apps-\(UUID())"),
                                                         manifests: MiniAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "m-\(UUID())"))),
                               traits: OrbitAppTraitsStore(url: FileManager.default.temporaryDirectory.appending(path: "traits-\(UUID()).json")),
                               operations: OrbitPublishStore(directory: FileManager.default.temporaryDirectory.appending(path: "ops-\(UUID())")),
                               defaults: UserDefaults(suiteName: "discovery-\(UUID())")!, clientVersion: "1")
    }

    @MainActor @Test func theServiceLaunchesWithTheDiscoveredAccountAndProject() async throws {
        let launched: JSONValue = ["structuredContent": ["threadId": "th-1", "status": "queued"]]
        let client = FakeExecutorBrowser([.value(Self.list([Self.project("p-orbit", "Orbit")])), .value(launched)],
                                         search: Self.search(accounts: "service: acc_a (devbox) | acc_b (laptop)"))
        let service = Self.service(client)
        await service.detect()
        #expect(service.discovery.t3AccountID == "acc_a")
        #expect(service.discovery.orbitProjectID == "p-orbit")
        #expect(service.canBuildWithT3)
        _ = try await service.launchThread(title: "t", message: "m")
        let launch = try #require(client.executor.calls.last)
        #expect(launch.input["accountId"] == "acc_a")
        #expect(launch.input["input"]?["projectId"] == "p-orbit")
        #expect(service.scratchNotice == nil)
    }

    @MainActor @Test func withoutAnOrbitProjectTheServiceUsesNoProjectAndSaysSoOnce() async throws {
        let launched: JSONValue = ["structuredContent": ["threadId": "th-1", "status": "queued"]]
        let client = FakeExecutorBrowser([.value(Self.list([])), .value(launched)], search: Self.search(accounts: "service: acc_a (devbox)"))
        let service = Self.service(client)
        _ = try await service.launchThread(title: "t", message: "m")
        #expect(client.executor.calls.last?.input["input"]?["scratch"] == true)
        #expect(service.scratchNotice == ExecutorDiscoveryParser.scratchNotice)
    }

    @MainActor @Test func withoutAT3AccountT3FeaturesStayOff() async throws {
        let client = FakeExecutorBrowser([], search: Self.search(accounts: nil))
        let service = Self.service(client)
        await service.detect()
        #expect(service.discovery.t3AccountID == nil)
        #expect(!service.canBuildWithT3)
        await #expect(throws: ExecutorError.t3NotLinked) { try await service.launchThread(title: "t", message: "m") }
        #expect(client.executor.calls.isEmpty)
    }

    @MainActor @Test func aFailedLookupSaysWhyInsteadOfNoAccount() async throws {
        let client = FakeExecutorBrowser([], search: Self.search(accounts: nil))
        client.browser.error = .network("offline")
        let service = Self.service(client)
        await #expect(throws: ExecutorError.network("offline")) { try await service.launchThread(title: "t", message: "m") }
        #expect(!service.accountsChecked)
        #expect(service.detectionFailure == ExecutorError.network("offline").errorDescription)
        client.browser.error = nil
        await #expect(throws: ExecutorError.t3NotLinked) { try await service.launchThread(title: "t", message: "m") }
        #expect(service.accountsChecked)
        #expect(service.detectionFailure == nil)
        client.browser.error = .network("offline")
        await service.redetect()
        #expect(service.detectionFailure != nil)
        await service.disconnect()
        #expect(!service.accountsChecked)
        #expect(service.detectionFailure == nil)
    }

    @MainActor @Test func buildsMayGoToT3WhileTheAccountIsStillLookedUp() async {
        let client = FakeExecutorBrowser([.value(Self.list([]))], search: Self.search(accounts: "service: acc_a (devbox)"))
        let gate = Gate()
        client.browser.beforeSearch = { await gate.wait() }
        let service = Self.service(client)
        #expect(!service.canBuildWithT3)
        let detection = Task { await service.detect() }
        while !service.isDetecting { await Task.yield() }
        #expect(service.canBuildWithT3)
        await gate.open()
        await detection.value
        #expect(service.canBuildWithT3)
    }

    @MainActor @Test func aNonRetryableLaunchFailureIsNotSentAgain() async throws {
        let created: JSONValue = ["structuredContent": ["id": "p-apps", "title": "Orbit Apps"]]
        let client = FakeExecutorBrowser([.value(Self.list([])), .value(Self.list([])), .value(created), .value(Self.list([]))],
                                         search: Self.search(accounts: "service: acc_a (devbox)"))
        let unavailable = ExecutorError.failed(ExecutorFailure(status: 503, code: "ServiceUnavailable", message: "Down", retryable: false))
        client.executor.failures[ExecutorConfig.Tool.t3ThreadLaunch] = unavailable
        let service = Self.service(client)
        await service.detect()
        await #expect(throws: unavailable) {
            _ = try await service.launchAppBuild(instruction: "a quiz", app: nil, source: "", requestID: UUID())
        }
        #expect(client.executor.calls.filter { $0.path == ExecutorConfig.Tool.t3ThreadLaunch }.count == 1)
    }

    @MainActor @Test func aGoneProjectIsLookedUpAgainOnce() async throws {
        let created: JSONValue = ["structuredContent": ["id": "p-apps", "title": "Orbit Apps"]]
        let client = FakeExecutorBrowser([.value(Self.list([])), .value(Self.list([])), .value(created),
                                          .value(Self.list([])), .value(created)],
                                         search: Self.search(accounts: "service: acc_a (devbox)"))
        let gone = ExecutorError.failed(ExecutorFailure(status: 404, code: "ProjectNotFound", message: "No such project", retryable: false))
        client.executor.failures[ExecutorConfig.Tool.t3ThreadLaunch] = gone
        let service = Self.service(client)
        await service.detect()
        await #expect(throws: gone) {
            _ = try await service.launchAppBuild(instruction: "a quiz", app: nil, source: "", requestID: UUID())
        }
        #expect(client.executor.calls.filter { $0.path == ExecutorConfig.Tool.t3ThreadLaunch }.count == 2)
        #expect(client.executor.calls.filter { $0.path == ExecutorConfig.Tool.t3ProjectList }.count == 3)
    }

    @MainActor @Test func twoFirstBuildsCreateOneAppsProject() async throws {
        let created: JSONValue = ["structuredContent": ["id": "p-apps", "title": "Orbit Apps"]]
        let client = FakeExecutorBrowser([.value(Self.list([])), .value(Self.list([])), .value(created)],
                                         search: Self.search(accounts: "service: acc_a (devbox)"))
        let service = Self.service(client)
        await service.detect()
        let arrivals = Arrivals()
        let gate = Gate()
        client.executor.beforeCall = {
            await arrivals.arrive()
            await gate.wait()
        }
        let first = Task { try await service.appsWorkspace() }
        while await arrivals.count == 0 { await Task.yield() }
        let second = Task { try await service.appsWorkspace() }
        for _ in 0..<20 { await Task.yield() }
        await gate.open()
        #expect(try await first.value.0.projectID == "p-apps")
        #expect(try await second.value.0.projectID == "p-apps")
        #expect(client.executor.calls.filter { $0.path == ExecutorConfig.Tool.t3ProjectCreate }.count == 1)
        #expect(client.executor.calls.filter { $0.path == ExecutorConfig.Tool.t3ProjectList }.count == 2)
    }

    @MainActor @Test func switchingTheAccountLooksUpItsProjects() async throws {
        let client = FakeExecutorBrowser([.value(Self.list([Self.project("p1", "Orbit")])), .value(Self.list([Self.project("p2", "Orbit")]))],
                                         search: Self.search(accounts: "service: acc_a (devbox) | acc_b (laptop)"))
        let service = Self.service(client)
        await service.detect()
        await service.selectT3Account("acc_b")
        #expect(service.discovery.t3AccountID == "acc_b")
        #expect(service.discovery.orbitProjectID == "p2")
        #expect(client.executor.calls.last?.input["accountId"] == "acc_b")
    }
}

/// Counts how many calls reached a point.
actor Arrivals {
    private(set) var count = 0

    func arrive() {
        count += 1
    }
}
