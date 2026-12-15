import Foundation

/// What a coding agent gets for an app build, the same for every agent.
enum AgentBuildPrompt {
    /// The marker the agent writes to `orbit.json` `package.build`: the full build UUID. An installed package
    /// carrying it finishes the build.
    static func source(buildID: UUID) -> String {
        buildID.uuidString.lowercased()
    }

    static func title(instruction: String, app: MiniAppManifest?) -> String {
        "Orbit app: \(app?.name ?? MiniAppBuild.shortTitle(instruction))"
    }

    /// The first prompt: the request, the app to change, how to build, test, deploy and report. It carries no
    /// user data: only the request and, for an edit, which Executor app to change.
    static func prompt(instruction: String, app: MiniAppManifest?, slug: String? = nil, source: String) -> String {
        var parts = ["Build a web app for Orbit, the owner's iPhone app. The request, as typed on the phone:\n\n\(instruction)"]
        if let app {
            parts.append("""
            This is an edit of the existing Orbit app „\(app.name)“, the Executor app `\(slug ?? "orbit-…")`. Read its \
            current Executor Git source first (`executor apps source \(slug ?? "<slug>")`, or \
            `tools.executor.appManagement.source`) and change that; never start from an older copy.
            """)
        } else {
            parts.append("""
            This is a new app. Name it `Orbit · <Name>` (German name), so its slug starts with `orbit-`.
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
        `tools.executor.appManagement.create` / `source` / `commit` / `deploy` instead. Orbit syncs the app and opens it.
        6. Do not change Orbit itself. If the app needs an Orbit change (a new bridge call, data source or native \
        feature), deploy the best version that works now and name the change.
        7. Never read or use the owner's real data (calendar, reminders, Health, other apps); there is none in this task.
        8. End with: the app's slug and deployed version, what you tested and how, and what is still missing.
        """)
        return parts.joined(separator: "\n\n")
    }

    /// Why the owner stopped the agent, when it is not a plain cancel.
    static let switchedToOrbitReason = "The owner built the app in Orbit instead."
}

/// Requests for T3 Code's tools, wrapped with the account id. Builds run in "No project" (`scratch`), and their
/// thread is archived when the build ends.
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

    /// The cheapest read, for "Test connection". Outside a T3 Code thread the list needs a project or all of them.
    static func testInput(accountID: String) -> JSONValue {
        wrap(["limit": 1, "allProjects": true], accountID: accountID)
    }

    static func task(fromLaunch value: JSONValue, title: String, accountID: String, now: Date) throws -> AgentTask {
        let result = try ExecutorClient.mcpToolValue(value)
        guard let threadID = result["threadId"]?.string else { throw ExecutorError.unreadableResponse("t3_thread_launch") }
        return AgentTask(threadID: threadID, title: title, link: result["link"]?.string.flatMap(URL.init(string:)),
                         status: result["status"]?.string ?? "starting", createdAt: now, agent: .t3Code, accountID: accountID)
    }

    /// Updates status, title and link from `t3_thread_read`.
    static func update(_ task: AgentTask, fromRead value: JSONValue) throws -> AgentTask {
        guard let thread = try ExecutorClient.mcpToolValue(value)["thread"] else { throw ExecutorError.unreadableResponse("t3_thread_read") }
        var task = task
        task.status = thread["status"]?.string ?? task.status
        task.title = thread["title"]?.string ?? task.title
        task.link = thread["link"]?.string.flatMap(URL.init(string:)) ?? task.link
        return task
    }
}

/// The OpenCode server's session tools as Executor lists them, found by name because their paths come from the
/// server's OpenAPI document (`opencode serve`, `/openapi.json`). OpenCode 2.x names them `session.active`,
/// `session.remove` and `session.interrupt` and takes the prompt as `{text}`; 1.x servers use `session.status`,
/// `session.delete`, `session.abort` and `{parts}`.
struct OpenCodeTools: Codable, Equatable, Sendable {
    var create: String
    var prompt: String
    var status: String
    var delete: String
    var abort: String?
    /// The session id's path parameter: `sessionID` in current servers, `id` in older ones.
    var sessionKey: String
    /// The prompt body is `{parts: [...]}` (1.x) rather than `{text}` (2.x).
    var promptParts: Bool
}

/// Requests for an OpenCode server, wrapped with the account id. OpenCode has no project-less session: a session
/// runs in the server's working directory. It is deleted when the build ends.
enum OpenCodeRequest {
    /// From a `search` of the `opencode` namespace. nil: a tool Orbit needs is missing.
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

    /// OpenCode 2.x takes the session and message ids from the client and answers a repeated create or prompt
    /// with the same session or message. Both derive from the build id, which the build record holds before the
    /// first call.
    static func sessionID(buildID: UUID) -> String {
        "ses_" + buildID.uuidString.lowercased().filter { $0 != "-" }
    }

    static func messageID(sessionID: String) -> String {
        "msg_" + sessionID.dropFirst("ses_".count)
    }

    /// 1.x servers pick their own ids.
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

    /// 2.x wraps answers in `data`.
    private static func payload(_ value: JSONValue) throws -> JSONValue {
        let result = try ExecutorClient.mcpToolValue(value)
        return result["data"] ?? result
    }

    /// The session exists but has no prompt yet: `AgentTask.created` until `promptInput` went through.
    static func task(fromCreate value: JSONValue, title: String, accountID: String, now: Date) throws -> AgentTask {
        guard let id = try payload(value)["id"]?.string else {
            throw ExecutorError.unreadableResponse("OpenCode session.create")
        }
        return AgentTask(threadID: id, title: title, link: nil, status: AgentTask.created, createdAt: now, agent: .openCode,
                         accountID: accountID)
    }

    /// Lists only working sessions: `{type: "running"}` (2.x) or `{type: "busy" | "retry"}` (1.x); a missing one
    /// is idle.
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

/// A coding agent as a place to build apps, for the build queue.
@MainActor
protocol AgentAppBuilding: AnyObject {
    /// The agent new builds go to.
    var agent: CodingAgent { get }
    /// Executor is connected and the agent answered lately.
    var isAvailable: Bool { get }
    /// The app was built by a coding agent or has server tools or own files, so its edits go there.
    func isBuiltByAgent(_ appID: String) -> Bool
    /// Creates the thread or session; the queue saves it before `start`. A T3 Code thread starts with its prompt, and
    /// the same `requestID` never starts a second one, so a launch whose answer got lost can be sent again. An
    /// OpenCode session comes back as `AgentTask.created`.
    func create(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> AgentTask
    /// Sends the prompt to a `created` session; a running task comes back as is.
    func start(_ task: AgentTask, request: MiniAppRequest, source: String) async throws -> AgentTask
    func refresh(_ task: AgentTask) async throws -> AgentTask
    /// Syncs, then returns the app published with `source`, if it arrived.
    func published(source: String) async -> MiniAppManifest?
    /// The app published with `source`, if an earlier sync brought it; no network.
    func arrived(source: String) -> MiniAppManifest?
    /// The build is over: stops the work if `stop` (`reason` goes to a T3 Code thread), then archives the thread or
    /// deletes the session. Saved before it returns and retried until it went through, so it survives being offline.
    func end(_ task: AgentTask, stop: Bool, reason: String?)
}

/// `AgentAppBuilding` over the Executor connection; `manifest` reads a synced app from the phone's store.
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
