import Foundation

enum AgentBuildPrompt {
    static func source(buildID: UUID) -> String {
        buildID.uuidString.lowercased()
    }

    static func title(instruction: String, app: MiniAppManifest?) -> String {
        "Orbit app: \(app?.name ?? MiniAppBuild.shortTitle(instruction))"
    }

    static func prompt(instruction: String, app: MiniAppManifest?, slug: String? = nil, source: String) -> String {
        var parts = ["Build a mini-app or widget for Orbit, the owner's iPhone app. The request, as typed on the phone:\n\n\(instruction)"]
        if let app {
            parts.append("""
            This is an edit of the existing Orbit app “\(app.name)”, the Executor app `\(slug ?? "orbit-…")`. Read its \
            current Executor Git source first (`executor apps source \(slug ?? "<slug>")`, or \
            `tools.executor.appManagement.source`) and change that; never start from an older copy.
            """)
        } else {
            parts.append("""
            This is a new app. Name it `Orbit · <Name>`, so its slug starts with `orbit-`.
            """)
        }
        parts.append("""
        How to work:
        1. Read the guide through Executor: `skills({ app: "orbit", name: "orbit-app" })`. It describes the package \
        (`orbit.json`, `ui/index.html`, `ui/public/`), the iPhone and iPhone Duo layout rules and the test harness.
        2. Work in a new folder `<slug>/` in the current directory. The Executor app is the source of truth; do not \
        push anywhere.
        3. Set `package.build` in `orbit.json` to exactly `"\(source)"`. Orbit finishes this build when a package \
        carrying that build id arrives.
        4. Test with the guide's harness (mock `window.orbit`, sample data only) in a headless browser if one runs \
        here; validate with `tools.orbit.validate`.
        5. Deploy with the Executor CLI (`executor apps deploy`). If the CLI is not signed in, use \
        `tools.executor.appManagement.create` / `source` / `commit` / `deploy` instead. Orbit syncs the result into its Library.
        6. Do not change Orbit itself. If the app needs an Orbit change (a new bridge call, data source or native \
        feature), deploy the best version that works now and name the change.
        7. Never read or use the owner's real data (calendar, reminders, Health, other apps); there is none in this task.
        8. End with: the app's slug and deployed version, what you tested and how, and what is still missing.
        """)
        return parts.joined(separator: "\n\n")
    }

    static let switchedToOrbitReason = "The owner built the app in Orbit instead."
}

enum T3AppBuildRequest {
    static func wrap(_ input: JSONValue, accountID: String) -> JSONValue {
        ["accountId": .string(accountID), "input": input]
    }

    static func launchInput(title: String, message: String, accountID: String, clientRequestID: UUID) -> JSONValue {
        wrap([
            "title": .string(title),
            "message": .string(message),
            "clientRequestId": .string(clientRequestID.uuidString.lowercased()),
            "scratch": true,
        ], accountID: accountID)
    }

    static func readInput(threadID: String, accountID: String) -> JSONValue {
        wrap(["threadId": .string(threadID), "limit": 1], accountID: accountID)
    }

    static func interruptInput(threadID: String, accountID: String, reason: String?) -> JSONValue {
        var input: [String: JSONValue] = ["threadId": .string(threadID), "stop": true]
        if let reason { input["reason"] = .string(reason) }
        return wrap(.object(input), accountID: accountID)
    }

    static func archiveInput(threadID: String, accountID: String) -> JSONValue {
        wrap(["threadId": .string(threadID), "action": "archive"], accountID: accountID)
    }

    static func testInput(accountID: String) -> JSONValue {
        wrap(["limit": 1, "allProjects": true], accountID: accountID)
    }

    static func task(fromLaunch value: JSONValue, title: String, accountID: String, now: Date) throws -> AgentTask {
        let result = try ExecutorClient.mcpToolValue(value)
        guard let threadID = result["threadId"]?.string else { throw ExecutorError.unreadableResponse("t3_thread_launch") }
        return AgentTask(threadID: threadID, title: title, link: result["link"]?.string.flatMap(URL.init(string:)),
                         status: result["status"]?.string ?? "starting", createdAt: now, agent: .t3Code, accountID: accountID)
    }

    static func update(_ task: AgentTask, fromRead value: JSONValue) throws -> AgentTask {
        guard let thread = try ExecutorClient.mcpToolValue(value)["thread"] else { throw ExecutorError.unreadableResponse("t3_thread_read") }
        var task = task
        task.status = thread["status"]?.string ?? task.status
        task.title = thread["title"]?.string ?? task.title
        task.link = thread["link"]?.string.flatMap(URL.init(string:)) ?? task.link
        return task
    }
}

struct OpenCodeTools: Codable, Equatable, Sendable {
    var create: String
    var prompt: String
    var status: String
    var delete: String
    var abort: String?
    var sessionKey: String
    var promptParts: Bool
}

enum OpenCodeRequest {
    static func tools(fromSearch value: JSONValue) -> OpenCodeTools? {
        let items = value["items"]?.array ?? []
        func find(_ operation: String) -> JSONValue? {
            items.first { item in
                guard let path = item["path"]?.string, path.hasPrefix(CodingAgent.openCode.toolsPath + ".") else { return false }
                let name = path.dropFirst(CodingAgent.openCode.toolsPath.count).lowercased().filter { $0.isLetter }
                return name.contains("session") && name.replacingOccurrences(of: "session", with: "") == operation
            }
        }
        func path(_ operations: String...) -> String? {
            operations.lazy.compactMap { find($0)?["path"]?.string }.first
        }
        guard let create = path("create"), let prompt = find("promptasync") ?? find("prompt"),
              let promptPath = prompt["path"]?.string, let status = path("active", "status"),
              let delete = path("remove", "delete") else { return nil }
        let promptType = prompt["input"]?.string ?? ""
        return OpenCodeTools(create: create, prompt: promptPath, status: status, delete: delete,
                             abort: path("interrupt", "abort"), sessionKey: promptType.contains("sessionID") ? "sessionID" : "id",
                             promptParts: promptType.contains("parts"))
    }

    static func sessionID(buildID: UUID) -> String {
        "ses_" + buildID.uuidString.lowercased().filter { $0 != "-" }
    }

    static func messageID(sessionID: String) -> String {
        "msg_" + sessionID.dropFirst("ses_".count)
    }

    static func createInput(title: String, buildID: UUID, tools: OpenCodeTools, accountID: String) -> JSONValue {
        var body: [String: JSONValue] = ["title": .string(title)]
        if !tools.promptParts { body["id"] = .string(sessionID(buildID: buildID)) }
        return T3AppBuildRequest.wrap(["body": .object(body)], accountID: accountID)
    }

    static func promptInput(sessionID: String, message: String, tools: OpenCodeTools, accountID: String) -> JSONValue {
        let body: JSONValue = tools.promptParts
            ? ["parts": [["type": "text", "text": .string(message)]]]
            : ["id": .string(messageID(sessionID: sessionID)), "text": .string(message)]
        return T3AppBuildRequest.wrap(["path": .object([tools.sessionKey: .string(sessionID)]), "body": body], accountID: accountID)
    }

    static func sessionInput(sessionID: String, tools: OpenCodeTools, accountID: String) -> JSONValue {
        T3AppBuildRequest.wrap(["path": .object([tools.sessionKey: .string(sessionID)])], accountID: accountID)
    }

    static func statusInput(accountID: String) -> JSONValue {
        T3AppBuildRequest.wrap([:], accountID: accountID)
    }

    private static func payload(_ value: JSONValue) throws -> JSONValue {
        let result = try ExecutorClient.mcpToolValue(value)
        return result["data"] ?? result
    }

    static func task(fromCreate value: JSONValue, title: String, accountID: String, now: Date) throws -> AgentTask {
        guard let id = try payload(value)["id"]?.string else {
            throw ExecutorError.unreadableResponse("OpenCode session.create")
        }
        return AgentTask(threadID: id, title: title, link: nil, status: AgentTask.created, createdAt: now, agent: .openCode,
                         accountID: accountID)
    }

    static func update(_ task: AgentTask, fromStatus value: JSONValue) throws -> AgentTask {
        let statuses = try payload(value)
        var task = task
        switch statuses[task.threadID]?["type"]?.string {
        case "running"?, "busy"?, "retry"?: task.status = "running"
        default: task.status = "idle"
        }
        return task
    }
}

@MainActor
protocol AgentAppBuilding: AnyObject {
    var agent: CodingAgent { get }
    var isAvailable: Bool { get }
    func isBuiltByAgent(_ appID: String) -> Bool
    func create(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> AgentTask
    func start(_ task: AgentTask, request: MiniAppRequest, source: String) async throws -> AgentTask
    func refresh(_ task: AgentTask) async throws -> AgentTask
    func published(source: String) async -> MiniAppManifest?
    func arrived(source: String) -> MiniAppManifest?
    func end(_ task: AgentTask, stop: Bool, reason: String?)
}

@MainActor
final class ExecutorAgentAppBuilds: AgentAppBuilding {
    private let executor: ExecutorService
    private let manifest: @MainActor (String) -> MiniAppManifest?

    init(executor: ExecutorService, manifest: @escaping @MainActor (String) -> MiniAppManifest?) {
        self.executor = executor
        self.manifest = manifest
    }

    var agent: CodingAgent { executor.codingAgent }

    var isAvailable: Bool { executor.canBuildWithAgent }

    func isBuiltByAgent(_ appID: String) -> Bool {
        executor.needsAgent(appID)
    }

    func create(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> AgentTask {
        try await executor.createAppBuild(instruction: request.instruction, app: request.current, source: source, requestID: requestID)
    }

    func start(_ task: AgentTask, request: MiniAppRequest, source: String) async throws -> AgentTask {
        try await executor.startAppBuild(task, instruction: request.instruction, app: request.current, source: source)
    }

    func refresh(_ task: AgentTask) async throws -> AgentTask {
        try await executor.refreshAppBuild(task)
    }

    func published(source: String) async -> MiniAppManifest? {
        await executor.sync()
        return arrived(source: source)
    }

    func arrived(source: String) -> MiniAppManifest? {
        executor.appID(builtBy: source).flatMap(manifest)
    }

    func end(_ task: AgentTask, stop: Bool, reason: String?) {
        executor.endAppBuild(task, stop: stop, reason: reason)
    }
}
