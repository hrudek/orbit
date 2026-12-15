import Foundation

/// One file of an Executor app's source: text, bytes sent as base64, or a Git blob Executor keeps.
enum ExecutorSourceFile: Equatable, Sendable {
    case text(path: String, content: String)
    case data(path: String, content: Data)
    /// A file listed without its bytes; sending it back unchanged keeps it.
    case object(path: String, object: String, size: Int)

    var path: String {
        switch self {
        case .text(let path, _), .data(let path, _), .object(let path, _, _): path
        }
    }

    var json: JSONValue {
        switch self {
        case .text(let path, let content): ["path": .string(path), "content": .string(content)]
        case .data(let path, let content):
            ["path": .string(path), "content": .string(content.base64EncodedString()), "encoding": "base64"]
        case .object(let path, let object, let size): ["path": .string(path), "object": .string(object), "size": .int(size)]
        }
    }

    init(json: JSONValue) throws {
        guard let path = json["path"]?.string else { throw ExecutorError.unreadableResponse("source file without path") }
        if let object = json["object"]?.string {
            self = .object(path: path, object: object, size: json["size"]?.int ?? 0)
        } else if let content = json["content"]?.string {
            if json["encoding"]?.string == "base64" {
                guard let data = Data(base64Encoded: content) else { throw ExecutorError.unreadableResponse("base64 of \(path)") }
                self = .data(path: path, content: data)
            } else {
                self = .text(path: path, content: content)
            }
        } else {
            throw ExecutorError.unreadableResponse("source file \(path) without content")
        }
    }

    static func files(_ json: JSONValue?) throws -> [ExecutorSourceFile] {
        guard let array = json?.array else { throw ExecutorError.unreadableResponse("source without files") }
        return try array.map(ExecutorSourceFile.init(json:))
    }
}

/// An app as `appManagement.list` and friends describe it.
struct ExecutorApp: Equatable, Sendable {
    /// `app_<uuid>`, immutable.
    var id: String
    var slug: String
    var name: String
    var activeVersion: String?

    init(id: String, slug: String, name: String, activeVersion: String? = nil) {
        self.id = id
        self.slug = slug
        self.name = name
        self.activeVersion = activeVersion
    }

    init(json: JSONValue) throws {
        guard let id = json["id"]?.string, let slug = json["slug"]?.string else {
            throw ExecutorError.unreadableResponse("app without id or slug")
        }
        self.init(id: id, slug: slug, name: json["name"]?.string ?? slug,
                  activeVersion: json["activeVersion"]?.string ?? json["activeDeployment"]?.string)
    }
}

/// The private working branch: `appManagement.source`.
struct ExecutorWorkingSource: Equatable, Sendable {
    var commit: String
    var files: [ExecutorSourceFile]
    var canEdit: Bool
}

/// The files of one deployed version: `apps.source`.
struct ExecutorDeployedSource: Equatable, Sendable {
    /// The deployment (`dpl_…`).
    var id: String
    var sourceCommit: String?
    var files: [ExecutorSourceFile]
}

struct ExecutorCommitResult: Equatable, Sendable {
    var commit: String
    var removedCount: Int
    var removedPaths: [String]
}

struct ExecutorDeployResult: Equatable, Sendable {
    var app: ExecutorApp
    /// The new version (`dpl_…`).
    var version: String
    var sourceCommit: String?
}

struct ExecutorAppVersion: Equatable, Sendable {
    var id: String
    var createdAt: String
    var fileCount: Int
}

/// Executor's app management tools (`tools.executor.appManagement.*`, `apps.*`, `framework.release`) with typed
/// results. A call that pauses for approval throws `ExecutorError.failed` with `kind == .approvalRequired`.
actor ExecutorAppsClient {
    enum Tool {
        static let context = "tools.executor.context.get"
        static let list = "tools.executor.appManagement.list"
        static let create = "tools.executor.appManagement.create"
        static let workingSource = "tools.executor.appManagement.source"
        static let commit = "tools.executor.appManagement.commit"
        static let deploy = "tools.executor.appManagement.deploy"
        static let frameworkRelease = "tools.executor.framework.release"
        static let deployedSource = "tools.executor.apps.source"
        static let versions = "tools.executor.apps.versions"
        static let activate = "tools.executor.apps.activate"
        static let remove = "tools.executor.apps.remove"
    }

    private let client: any ExecutorToolCalling
    private var organizationSlug: String?

    /// `organization` is the discovered slug; without it the first call reads `context.get`.
    init(client: any ExecutorToolCalling, organization: String? = nil) {
        self.client = client
        organizationSlug = organization
    }

    func organization() async throws -> String {
        if let organizationSlug { return organizationSlug }
        let context = try await value(Tool.context, input: [:])
        guard let slug = context["slug"]?.string ?? context["organization"]?.string else {
            throw ExecutorError.unreadableResponse("context without organization")
        }
        organizationSlug = slug
        return slug
    }

    func list() async throws -> [ExecutorApp] {
        let value = try await value(Tool.list, input: ["path": ["organization": .string(try await organization())]])
        guard let apps = value.array else { throw ExecutorError.unreadableResponse("app list") }
        return try apps.map(ExecutorApp.init(json:))
    }

    /// The `apps` dependency version every package.json names.
    func frameworkRelease() async throws -> String {
        let value = try await value(Tool.frameworkRelease, input: ["path": ["organization": .string(try await organization())]])
        guard let version = value["version"]?.string else { throw ExecutorError.unreadableResponse("framework release") }
        return version
    }

    func create(name: String, files: [ExecutorSourceFile]) async throws -> ExecutorApp {
        try ExecutorApp(json: try await value(Tool.create, input: [
            "path": ["organization": .string(try await organization())],
            "body": ["name": .string(name), "files": .array(files.map(\.json))],
        ]))
    }

    func workingSource(app: String) async throws -> ExecutorWorkingSource {
        let value = try await value(Tool.workingSource, input: try await appPath(app))
        guard let commit = value["revision"]?["commit"]?.string else { throw ExecutorError.unreadableResponse("source without revision") }
        return ExecutorWorkingSource(commit: commit, files: try ExecutorSourceFile.files(value["files"]),
                                     canEdit: value["canEdit"]?.bool ?? false)
    }

    /// The active version's files, or those of `version`.
    func deployedSource(app: String, version: String? = nil) async throws -> ExecutorDeployedSource {
        var input = try await appPath(app)
        if let version { input = merged(input, ["query": ["version": .string(version)]]) }
        let value = try await value(Tool.deployedSource, input: input)
        guard let id = value["id"]?.string else { throw ExecutorError.unreadableResponse("deployed source without id") }
        return ExecutorDeployedSource(id: id, sourceCommit: value["sourceCommit"]?.string,
                                      files: try ExecutorSourceFile.files(value["files"]))
    }

    /// Saves the complete file list on top of `expected`; a stale `expected` fails with a source conflict.
    func commit(app: String, expected: String, files: [ExecutorSourceFile], message: String) async throws -> ExecutorCommitResult {
        let value = try await value(Tool.commit, input: merged(try await appPath(app), ["body": [
            "expected": .string(expected), "files": .array(files.map(\.json)), "message": .string(message),
        ]]))
        guard let commit = value["revision"]?["commit"]?.string else { throw ExecutorError.unreadableResponse("commit without revision") }
        return ExecutorCommitResult(commit: commit, removedCount: value["removed"]?["count"]?.int ?? 0,
                                    removedPaths: value["removed"]?["paths"]?.array?.compactMap(\.string) ?? [])
    }

    func deploy(app: String, files: [ExecutorSourceFile]) async throws -> ExecutorDeployResult {
        try await deploy(app: app, body: ["files": .array(files.map(\.json))])
    }

    func deploy(app: String, commit: String) async throws -> ExecutorDeployResult {
        try await deploy(app: app, body: ["commit": .string(commit)])
    }

    private func deploy(app: String, body: JSONValue) async throws -> ExecutorDeployResult {
        let value = try await value(Tool.deploy, input: merged(try await appPath(app), ["body": body]))
        let version = value["version"] ?? value["deployment"]
        guard let id = version?["id"]?.string else { throw ExecutorError.unreadableResponse("deploy without version") }
        return ExecutorDeployResult(app: try ExecutorApp(json: value["app"] ?? .null), version: id,
                                    sourceCommit: version?["sourceCommit"]?.string)
    }

    func versions(app: String) async throws -> [ExecutorAppVersion] {
        let value = try await value(Tool.versions, input: try await appPath(app))
        guard let versions = value.array else { throw ExecutorError.unreadableResponse("versions") }
        return try versions.map { version in
            guard let id = version["id"]?.string else { throw ExecutorError.unreadableResponse("version without id") }
            return ExecutorAppVersion(id: id, createdAt: version["createdAt"]?.string ?? "", fileCount: version["fileCount"]?.int ?? 0)
        }
    }

    /// Makes `version` active if `expectedVersion` still is; else fails with `AppVersionChanged`.
    func activate(app: String, version: String, expectedVersion: String?) async throws -> ExecutorApp {
        try ExecutorApp(json: try await value(Tool.activate, input: merged(try await appPath(app), ["body": [
            "version": .string(version), "expectedVersion": expectedVersion.map(JSONValue.string) ?? .null,
        ]])))
    }

    /// Deletes the app permanently.
    func remove(app: String) async throws {
        _ = try await value(Tool.remove, input: try await appPath(app))
    }

    private func appPath(_ app: String) async throws -> JSONValue {
        ["path": ["organization": .string(try await organization()), "app": .string(app)]]
    }

    private func merged(_ base: JSONValue, _ extra: JSONValue) -> JSONValue {
        .object((base.object ?? [:]).merging(extra.object ?? [:]) { $1 })
    }

    private func value(_ path: String, input: JSONValue) async throws -> JSONValue {
        switch try await client.call(path, input: input) {
        case .value(let value): return value
        case .approvalRequired(let approval): throw ExecutorError.failed(.approvalRequired(approval))
        }
    }
}
