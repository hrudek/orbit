import Foundation

/// Where T3 Code builds Orbit apps: the "Orbit Apps" project, or the "No project" scratch space when Orbit could
/// not create one. The model selection is passed with every launch, so a project without a default model works.
struct T3Workspace: Codable, Equatable, Sendable {
    /// nil: the scratch space.
    var projectID: String?
    var modelSelection: JSONValue?

    var isScratch: Bool { projectID == nil }
}

/// Requests for T3 Code app builds: find or create the workspace, launch the thread, stop it.
enum T3AppBuildRequest {
    static let projectTitle = "Orbit Apps"

    /// The marker the agent writes to `orbit.json` `package.build`: the full build UUID. An installed package
    /// carrying it finishes the build.
    static func source(buildID: UUID) -> String {
        buildID.uuidString.lowercased()
    }

    static func title(instruction: String, app: MiniAppManifest?) -> String {
        if let app { return "Orbit app: \(app.name)" }
        let short = MiniAppBuild.shortTitle(instruction)
        return "Orbit app: \(short)"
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
        2. Work in `apps/<slug>/` in this workspace and commit there. There is no remote; do not push.
        3. Set `package.build` in `orbit.json` to exactly `"\(source)"`. Orbit finishes this build when a package \
        carrying that build id arrives.
        4. Test with the guide's harness (mock `window.orbit`, sample data only) in a headless browser if one runs \
        here; validate with `tools.orbit.validate`.
        5. Deploy with the Executor CLI (`executor apps deploy`). If the CLI is not signed in, use \
        `tools.executor.appManagement.create` / `source` / `commit` / `deploy` instead. Orbit syncs the app and opens it.
        6. Do not change Orbit itself from this workspace. If the app needs an Orbit change (a new bridge call, data \
        source or native feature), deploy the best version that works now and name the change.
        7. Never read or use the owner's real data (calendar, reminders, Health, other apps); there is none in this task.
        8. End with: the app's slug and deployed version, what you tested and how, and what is still missing.
        """)
        return parts.joined(separator: "\n\n")
    }

    static func listInput(accountID: String) -> JSONValue {
        T3TaskRequest.wrap(["limit": 200], accountID: accountID)
    }

    /// From `t3_project_list`: the "Orbit Apps" project if it exists, and a model selection to use, its own or the
    /// first project's that has one.
    static func workspace(fromList value: JSONValue) throws -> (existing: T3Workspace?, model: JSONValue?) {
        guard let projects = try ExecutorClient.mcpToolValue(value)["projects"]?.array else {
            throw ExecutorError.unreadableResponse("t3_project_list")
        }
        let live = projects.filter { ($0["deletedAt"] ?? .null) == .null && ($0["archivedAt"] ?? .null) == .null }
        let fallback = live.lazy.compactMap { modelSelection($0["defaultModelSelection"]) }.first
        guard let project = live.first(where: { $0["title"]?.string == projectTitle }), let id = project["id"]?.string else {
            return (nil, fallback)
        }
        return (T3Workspace(projectID: id, modelSelection: modelSelection(project["defaultModelSelection"]) ?? fallback), fallback)
    }

    /// Only a title: T3 Code makes a git repository under ~/.t3/projects with a README and a first commit, and no
    /// remote. It refuses other fields in this form; the default model is set afterwards.
    static func createInput(accountID: String) -> JSONValue {
        T3TaskRequest.wrap(["title": .string(projectTitle)], accountID: accountID)
    }

    static func updateModelInput(projectID: String, model: JSONValue, accountID: String) -> JSONValue {
        T3TaskRequest.wrap(["projectId": .string(projectID), "defaultModelSelection": model], accountID: accountID)
    }

    static func workspace(fromCreate value: JSONValue, model: JSONValue?) throws -> T3Workspace {
        let project = try ExecutorClient.mcpToolValue(value)
        guard let id = project["id"]?.string else { throw ExecutorError.unreadableResponse("t3_project_create") }
        return T3Workspace(projectID: id, modelSelection: modelSelection(project["defaultModelSelection"]) ?? model)
    }

    /// `instanceId`, `model` and `options` of a project's default model, which `t3_thread_launch` takes as is.
    static func modelSelection(_ value: JSONValue?) -> JSONValue? {
        guard let instance = value?["instanceId"]?.string, let model = value?["model"]?.string else { return nil }
        var selection: [String: JSONValue] = ["instanceId": .string(instance), "model": .string(model)]
        if case .object(let options)? = value?["options"], !options.isEmpty { selection["options"] = .object(options) }
        return .object(selection)
    }

    /// The thread runs in the workspace root: the apps folder has no remote to branch from.
    static func launchInput(workspace: T3Workspace, title: String, message: String, accountID: String,
                            clientRequestID: UUID) -> JSONValue {
        var input: [String: JSONValue] = [
            "title": .string(title),
            "message": .string(message),
            "clientRequestId": .string(clientRequestID.uuidString.lowercased()),
        ]
        if let project = workspace.projectID {
            input["projectId"] = .string(project)
            input["workspaceStrategy"] = ["type": "root"]
        } else {
            input["scratch"] = true
        }
        if let model = workspace.modelSelection { input["modelSelection"] = model }
        return T3TaskRequest.wrap(.object(input), accountID: accountID)
    }

    /// Why the owner stopped the thread, when it is not a plain cancel.
    static let switchedToOrbitReason = "The owner built the app in Orbit instead."

    static func interruptInput(threadID: String, accountID: String, reason: String?) -> JSONValue {
        var input: [String: JSONValue] = ["threadId": .string(threadID), "stop": true]
        if let reason { input["reason"] = .string(reason) }
        return T3TaskRequest.wrap(.object(input), accountID: accountID)
    }

    /// Shown once when builds run in "No project".
    static let scratchNotice = """
    T3 Code builds in "No project" because Orbit could not create an "Orbit Apps" project. Create a project named \
    "Orbit Apps" in T3 Code to keep these apps in one folder.
    """
}

/// The workspace Orbit found or created, in app defaults (no secrets).
struct T3WorkspaceStore {
    var defaults: UserDefaults = .standard
    private static let key = "T3AppsWorkspace"
    private static let noticeKey = "T3AppsScratchNoticeShown"

    func load() -> T3Workspace? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(T3Workspace.self, from: $0) }
    }

    func save(_ workspace: T3Workspace?) {
        defaults.set(workspace.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
    }

    /// True the first time only.
    func takeScratchNotice() -> Bool {
        guard !defaults.bool(forKey: Self.noticeKey) else { return false }
        defaults.set(true, forKey: Self.noticeKey)
        return true
    }
}

/// T3 Code as a place to build apps, for the build queue.
@MainActor
protocol T3AppBuilding: AnyObject {
    /// Executor is connected and T3 Code answered lately.
    var isAvailable: Bool { get }
    /// The app was built by a T3 Code thread or has server tools or own files, so its edits go there.
    func isBuiltByT3(_ appID: String) -> Bool
    /// Starts the thread; the notice, if any, is for the owner once. The same `requestID` never starts a second
    /// thread, so a launch whose answer got lost can be sent again.
    func launch(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> (task: T3Task, notice: String?)
    func refresh(_ task: T3Task) async throws -> T3Task
    /// Syncs, then returns the app published with `source`, if it arrived.
    func published(source: String) async -> MiniAppManifest?
    /// The app published with `source`, if an earlier sync brought it; no network.
    func arrived(source: String) -> MiniAppManifest?
    /// Stops the thread, best effort; `reason` goes to the thread when there is one to tell.
    func stop(_ task: T3Task, reason: String?) async
}

/// `T3AppBuilding` over the Executor connection; `manifest` reads a synced app from the phone's store.
@MainActor
final class ExecutorT3AppBuilds: T3AppBuilding {
    private let executor: ExecutorService
    private let manifest: @MainActor (String) -> MiniAppManifest?

    init(executor: ExecutorService, manifest: @escaping @MainActor (String) -> MiniAppManifest?) {
        self.executor = executor
        self.manifest = manifest
    }

    var isAvailable: Bool { executor.canBuildWithT3 }

    func isBuiltByT3(_ appID: String) -> Bool {
        executor.needsT3(appID)
    }

    func launch(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> (task: T3Task, notice: String?) {
        try await executor.launchAppBuild(instruction: request.instruction, app: request.current, source: source, requestID: requestID)
    }

    func refresh(_ task: T3Task) async throws -> T3Task {
        try await executor.refreshAppBuild(task)
    }

    func published(source: String) async -> MiniAppManifest? {
        await executor.sync()
        return arrived(source: source)
    }

    func arrived(source: String) -> MiniAppManifest? {
        executor.appID(builtBy: source).flatMap(manifest)
    }

    func stop(_ task: T3Task, reason: String?) async {
        await executor.stopAppBuild(task, reason: reason)
    }
}
