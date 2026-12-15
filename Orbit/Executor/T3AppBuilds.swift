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

    /// The `source` the agent publishes with: tells Orbit the build is done, and later edits go back to T3 Code.
    static func source(buildID: UUID) -> String {
        "t3-code orbit-build \(buildID.uuidString.prefix(8).lowercased())"
    }

    /// The source of a T3 Code app restored on the phone: still a T3 app, so its edits go to T3 Code, but no build's.
    static let restoreSource = "t3-code orbit-restore"

    /// Whether an app was published by a T3 Code thread.
    static func isT3Source(_ source: String?) -> Bool {
        source?.hasPrefix("t3-code") == true
    }

    static func title(instruction: String, app: MiniAppManifest?) -> String {
        if let app { return "Orbit app: \(app.name)" }
        let short = MiniAppBuild.shortTitle(instruction)
        return "Orbit app: \(short)"
    }

    /// The first prompt: the request, the app to change, how to build, test, publish and report. It carries no
    /// user data: only the request and, for an edit, the app's manifest.
    /// `reservedIDs`: ids a new app must not take, the installed apps and the ones deleted on the phone that can
    /// still be restored.
    static func prompt(instruction: String, app: MiniAppManifest?, source: String, reservedIDs: Set<String> = []) -> String {
        var parts = ["Build a web app for Orbit, the owner's iPhone app. The request, as typed on the phone:\n\n\(instruction)"]
        if let app {
            var edit = """
            This is an edit of the existing app `\(app.id)` („\(app.name)“, version \(app.version)). Keep the id \
            and raise the version. Read it with `tools.orbit.miniapps.get({ id: "\(app.id)" })`.
            """
            if let json = try? app.encoded(), json.count <= 200_000 {
                edit += " The phone's current manifest, in case Executor does not have it yet:\n```json\n\(String(decoding: json, as: UTF8.self))\n```"
            }
            parts.append(edit)
        } else {
            var reuse = """
            This is a new app. First look in `apps/` of this workspace for an earlier app that fits the request \
            (apps deleted in Orbit keep their code here). If one fits, start from its code, but give the new app a \
            fresh id of its own and say which app you started from.
            """
            if !reservedIDs.isEmpty {
                reuse += " These ids are taken on the phone, also by deleted apps it can restore: \(reservedIDs.sorted().joined(separator: ", "))."
            }
            parts.append(reuse)
        }
        parts.append("""
        How to work:
        1. Read the guide through Executor: `skills({ app: "orbit", name: "orbit-app" })`, and publish as its section \
        "Tasks that say `tools.orbit.miniapps.put`" describes.
        2. Work in `apps/<app-id>/` in this workspace and commit there. There is no remote; do not push.
        3. Test with the guide's harness (mock `window.orbit`, sample data only) in a headless browser if one runs \
        here; otherwise at least `tools.orbit.miniapps.validate`.
        4. Publish with `tools.orbit.miniapps.put` and `source: "\(source)"` exactly. Orbit opens the app when it arrives.
        5. Do not change Orbit itself from this workspace. If the app needs an Orbit change (a new bridge call, data \
        source or native feature), publish the best version that works now and name the change.
        6. Never read or use the owner's real data (calendar, reminders, Health, other apps); there is none in this task.
        7. End with: the app id and version, what you tested and how, and what is still missing.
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
    /// The app was published by a T3 Code thread, so its edits go back there.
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
    private let reservedIDs: @MainActor () -> Set<String>

    init(executor: ExecutorService, manifest: @escaping @MainActor (String) -> MiniAppManifest?,
         reservedIDs: @escaping @MainActor () -> Set<String> = { [] }) {
        self.executor = executor
        self.manifest = manifest
        self.reservedIDs = reservedIDs
    }

    var isAvailable: Bool { executor.canBuildWithT3 }

    func isBuiltByT3(_ appID: String) -> Bool {
        T3AppBuildRequest.isT3Source(executor.source(of: appID))
    }

    func launch(_ request: MiniAppRequest, source: String, requestID: UUID) async throws -> (task: T3Task, notice: String?) {
        try await executor.launchAppBuild(instruction: request.instruction, app: request.current, source: source,
                                          reservedIDs: request.current == nil ? reservedIDs() : [], requestID: requestID)
    }

    func refresh(_ task: T3Task) async throws -> T3Task {
        try await executor.refreshAppBuild(task)
    }

    func published(source: String) async -> MiniAppManifest? {
        await executor.sync()
        return arrived(source: source)
    }

    func arrived(source: String) -> MiniAppManifest? {
        executor.appID(publishedWith: source).flatMap(manifest)
    }

    func stop(_ task: T3Task, reason: String?) async {
        await executor.stopAppBuild(task, reason: reason)
    }
}
