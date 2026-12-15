import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The deployment an edit started from and its source commit, captured when the edit is queued.
struct OrbitEditBase: Codable, Equatable, Sendable {
    var deployment: String
    var sourceCommit: String?
}

/// One publish of an app from this phone, saved after every step, so it resumes after a lost connection or a
/// termination without generating again.
struct OrbitPublishOperation: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case create, edit }

    enum Stage: String, Codable, Sendable {
        /// Only the manifest: the package is built when Executor answers.
        case draft
        /// `files` holds the package.
        case prepared
        /// The create request went out; its answer may be lost. Resuming looks for the app by `publishID` first.
        case createSent
        /// The app exists: `executorAppID`.
        case created
        /// The commit request went out (edit).
        case commitSent
        /// The edit is committed: `commit`.
        case committed
        /// Deployed: `version`. Only the install on the phone is left.
        case deployed
    }

    enum Blocked: Codable, Equatable, Sendable {
        /// The app changed in Executor since the version this edit started from.
        case changedElsewhere
        case failed(String)
    }

    struct File: Codable, Equatable, Sendable {
        var path: String
        var text: String

        init(_ file: ExecutorSourceFile) {
            path = file.path
            text = file.content
        }

        var source: ExecutorSourceFile { .text(path: path, content: text) }
    }

    /// Also `package.publishID` in `orbit.json` of a new app.
    var id: UUID
    var kind: Kind
    var stage: Stage
    /// The app's name; Executor's is `Orbit · <name>`.
    var name: String
    /// The name the create asks for, with ` 2`, ` 3` after a collision.
    var chosenName: String?
    /// The manifest as generated, until the package is built.
    var manifest: MiniAppManifest?
    var files: [File] = []
    /// Edit: the app's Orbit id.
    var orbitID: String?
    var executorAppID: String?
    var slug: String?
    /// Edit: the working commit the change goes on top of, the active deployment's `sourceCommit`.
    var baseCommit: String?
    var baseDeployment: String?
    var commit: String?
    var version: String?
    var blocked: Blocked?
    var lastError: String?
    var createdAt: Date
    /// The Executor organization the draft belongs to; it is only published there.
    var organization: String?
    /// The deploy request went out; its answer may be lost.
    var deploySent: Bool?

    var sourceFiles: [ExecutorSourceFile] { files.map(\.source) }
}

/// The saved operations: `Application Support/OrbitPublish/<id>.json`.
struct OrbitPublishStore: Sendable {
    var directory: URL

    static var shared: OrbitPublishStore {
        OrbitPublishStore(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "OrbitPublish", directoryHint: .isDirectory))
    }

    func all() -> [OrbitPublishOperation] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }
            .compactMap { try? Self.decoder.decode(OrbitPublishOperation.self, from: Data(contentsOf: directory.appending(path: $0))) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func load(_ id: UUID) -> OrbitPublishOperation? {
        (try? Data(contentsOf: url(id))).flatMap { try? Self.decoder.decode(OrbitPublishOperation.self, from: $0) }
    }

    func save(_ operation: OrbitPublishOperation) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(operation).write(to: url(operation.id), options: .atomic)
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(id))
    }

    private func url(_ id: UUID) -> URL {
        directory.appending(path: id.uuidString.lowercased() + ".json", directoryHint: .notDirectory)
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

enum OrbitPublishError: LocalizedError, Equatable {
    /// Offline or Executor failed: the draft is kept and the next sync tries again.
    case pending(String)
    /// The app changed in Executor since this edit started; the draft is kept, nothing is retried.
    case changedElsewhere
    /// Server tools or own public files: Orbit's AI can't edit it, T3 Code can.
    case needsT3
    /// Saved while signed in to another Executor organization: it is never published here.
    case otherAccount
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .pending: "Nicht gespeichert – wird erneut versucht."
        case .changedElsewhere: "App wurde woanders geändert. Deine Änderung ist als Entwurf gespeichert."
        case .needsT3: "This app has server tools or its own files; T3 Code edits it."
        case .otherAccount: "Dieser Entwurf gehört zu einem anderen Executor-Konto."
        case .failed(let message): message
        }
    }
}

/// Publishes apps made or changed on the phone to Executor, then installs the deployed version.
///
/// New app: package (with vendored libraries) → `appManagement.create` (`Orbit · <Name>`, ` 2` … on a collision)
/// → `deploy {files}` → install. Edit: the working commit must still be the active deployment's `sourceCommit`;
/// the in-app AI only changes `orbit.json`'s manifest, `ui/index.html` and `ui/public/vendor/` → `commit
/// {expected}` → `deploy {commit}` → install. Every step is saved first.
final class OrbitPublisher: Sendable {
    let apps: ExecutorAppsClient
    let syncer: OrbitAppSyncer
    let operations: OrbitPublishStore
    /// Fetches a library to vendor, as text.
    private let download: @Sendable (URL) async throws -> String
    private let now: @Sendable () -> Date

    static let namePrefix = "Orbit · "
    static let maxNameAttempts = 20

    init(apps: ExecutorAppsClient, syncer: OrbitAppSyncer, operations: OrbitPublishStore,
         download: @escaping @Sendable (URL) async throws -> String, now: @escaping @Sendable () -> Date = { .now }) {
        self.apps = apps
        self.syncer = syncer
        self.operations = operations
        self.download = download
        self.now = now
    }

    /// Downloads with `http`, failing for non-2xx answers.
    static func downloader(_ http: any HTTPClient) -> @Sendable (URL) async throws -> String {
        { url in
            let (data, response) = try await http.send(URLRequest(url: url, timeoutInterval: 30))
            guard (200..<300).contains(response.statusCode) else { throw ExecutorError.server(response.statusCode) }
            guard let text = String(data: data, encoding: .utf8) else { throw OrbitPublishError.failed("\(url) is not text") }
            return text
        }
    }

    // MARK: Entry points

    /// Saves a draft without publishing it: a new app (`orbitID` nil) or an edit of the installed app, based on the
    /// deployment the phone runs. `organization` is the account it belongs to.
    @discardableResult
    func saveDraft(_ manifest: MiniAppManifest, orbitID: String?, base: OrbitEditBase? = nil,
                   organization: String?) throws -> OrbitPublishOperation {
        var operation = OrbitPublishOperation(id: UUID(), kind: orbitID == nil ? .create : .edit, stage: .draft, name: manifest.name,
                                              manifest: manifest, orbitID: orbitID, createdAt: now())
        operation.organization = organization
        if let orbitID {
            guard let installed = syncer.store.current(orbitID) else { throw OrbitPublishError.failed("The app is not installed.") }
            if syncer.traits.load()[orbitID]?.needsT3 == true { throw OrbitPublishError.needsT3 }
            operation.executorAppID = installed.install.executorAppID
            operation.slug = installed.install.slug
            // The version the edit started from, which may be older than the one installed now.
            let started = base ?? OrbitEditBase(deployment: installed.install.deploymentID, sourceCommit: installed.install.sourceCommit)
            operation.baseDeployment = started.deployment
            operation.baseCommit = started.sourceCommit
            operation.organization = installed.install.organization
        }
        try operations.save(operation)
        return operation
    }

    /// Saves a draft for a new app and publishes it. Without an answer for the organization the draft stays unbound
    /// and waits for "Speichern".
    func publishNew(_ manifest: MiniAppManifest) async throws -> OrbitInstalledApp {
        let organization: String
        do {
            organization = try await apps.organization()
        } catch {
            try saveDraft(manifest, orbitID: nil, organization: nil)
            throw OrbitPublishError.pending(ExecutorService.message(for: error))
        }
        return try await run(saveDraft(manifest, orbitID: nil, organization: organization).id)
    }

    /// Saves a draft for an edit of the installed app `orbitID`, started from `base`, and publishes it.
    func publishEdit(_ manifest: MiniAppManifest, orbitID: String, base: OrbitEditBase? = nil) async throws -> OrbitInstalledApp {
        try await run(saveDraft(manifest, orbitID: orbitID, base: base, organization: nil).id)
    }

    /// Resumes every saved operation that isn't blocked; the sync calls it. Returns the installed Orbit ids.
    func resumeAll() async -> [String] {
        var installed: [String] = []
        for operation in operations.all() where operation.blocked == nil && operation.organization != nil {
            if let app = try? await run(operation.id) { installed.append(app.orbitID) }
        }
        return installed
    }

    /// "Erneut versuchen" for a blocked draft: an edit starts again from the current version in Executor. A draft of
    /// unknown organization ("Speichern") is bound to the current one first.
    func retry(_ id: UUID) async throws -> OrbitInstalledApp {
        guard var operation = operations.load(id) else { throw OrbitPublishError.failed("The draft is gone.") }
        if operation.organization == nil { operation.organization = try await apps.organization() }
        if operation.kind == .edit, operation.blocked == .changedElsewhere {
            operation.stage = .draft
            operation.baseCommit = nil
            operation.baseDeployment = nil
            operation.commit = nil
            operation.deploySent = nil
        }
        operation.blocked = nil
        try operations.save(operation)
        return try await run(id)
    }

    func discard(_ id: UUID) {
        operations.delete(id)
    }

    // MARK: Steps

    /// Runs the saved operation from its stage to the end, in the sync queue.
    func run(_ id: UUID) async throws -> OrbitInstalledApp {
        try await syncer.serialized { [self] in
            guard var operation = operations.load(id) else { throw OrbitPublishError.failed("The draft is gone.") }
            do {
                let organization = try await apps.organization()
                // A draft of unknown organization is published only by "Speichern", which binds it.
                guard operation.organization == organization else { throw OrbitPublishError.otherAccount }
                let installed = try await advance(&operation)
                operations.delete(id)
                return installed
            } catch {
                throw failed(&operation, error)
            }
        }
    }

    private func failed(_ operation: inout OrbitPublishOperation, _ error: any Error) -> any Error {
        let message = ExecutorService.message(for: error)
        let result: any Error
        switch error {
        case let publish as OrbitPublishError where publish == .changedElsewhere:
            operation.blocked = .changedElsewhere
            result = error
        case let publish as OrbitPublishError where publish == .otherAccount:
            return error
        case let publish as OrbitPublishError where publish == .needsT3:
            operations.delete(operation.id)
            return error
        case let failure as ExecutorError where failure.failure?.kind == .sourceConflict:
            operation.blocked = .changedElsewhere
            result = OrbitPublishError.changedElsewhere
        case let failure as ExecutorError where [.notConnected, .unauthorized, .approvalDeclined].contains(failure):
            result = OrbitPublishError.pending(message)
        case _ where TransientFailure.isTransient(error) || error is URLError:
            result = OrbitPublishError.pending(message)
        default:
            operation.blocked = .failed(message)
            result = OrbitPublishError.failed(message)
        }
        operation.lastError = message
        try? operations.save(operation)
        return result
    }

    private func save(_ operation: OrbitPublishOperation) throws {
        try operations.save(operation)
    }

    private func advance(_ operation: inout OrbitPublishOperation) async throws -> OrbitInstalledApp {
        while true {
            switch (operation.kind, operation.stage) {
            case (.create, .draft):
                try await prepareNew(&operation)
            case (.create, .prepared), (.create, .createSent):
                try await create(&operation)
            case (.create, .created):
                try await deploy(&operation)
            case (.edit, .draft):
                try await prepareEdit(&operation)
            case (.edit, .prepared), (.edit, .commitSent):
                try await commit(&operation)
            case (.edit, .committed):
                try await deploy(&operation)
            case (_, .deployed):
                // The publisher never installs a package itself: the sync installs the active version.
                guard let app = operation.executorAppID else { throw OrbitPublishError.failed("No app id.") }
                guard let installed = try await syncer.installActive(appID: app) else {
                    throw OrbitPublishError.failed("Executor has no active version of “\(operation.name)” yet.")
                }
                return installed
            default:
                throw OrbitPublishError.failed("Unexpected step \(operation.stage.rawValue).")
            }
        }
    }

    /// Deploys the created app's files or the edit's commit. After a sent deploy whose answer is unknown, the active
    /// version decides: ours is done; the edit's base (or none for a new app) means it never landed, so it deploys
    /// again; anything else is a change elsewhere.
    private func deploy(_ operation: inout OrbitPublishOperation) async throws {
        guard let app = operation.executorAppID else { throw OrbitPublishError.failed("No app id.") }
        if operation.deploySent == true {
            let active = try await apps.list().first(where: { $0.id == app })?.activeVersion
            if operation.kind == .create {
                if active != nil {
                    operation.stage = .deployed
                    try save(operation)
                    return
                }
            } else if let active {
                let deployed = try await apps.deployedSource(app: app, version: active)
                if deployed.sourceCommit == operation.commit {
                    operation.stage = .deployed
                    try save(operation)
                    return
                }
                guard active == operation.baseDeployment else { throw OrbitPublishError.changedElsewhere }
            } else {
                throw OrbitPublishError.changedElsewhere
            }
        }
        operation.deploySent = true
        try save(operation)
        let result: ExecutorDeployResult
        if operation.kind == .create {
            result = try await apps.deploy(app: app, files: operation.sourceFiles)
        } else {
            guard let commit = operation.commit else { throw OrbitPublishError.failed("No commit.") }
            result = try await apps.deploy(app: app, commit: commit)
        }
        operation.version = result.version
        operation.slug = result.app.slug
        operation.stage = .deployed
        try save(operation)
    }

    // MARK: Create

    private func prepareNew(_ operation: inout OrbitPublishOperation) async throws {
        guard let manifest = operation.manifest else { throw OrbitPublishError.failed("The draft has no manifest.") }
        let framework = try await apps.frameworkRelease()
        let (page, vendored) = try await vendor(manifest)
        operation.files = try OrbitPackage.split(page, metadata: .init(publishID: operation.id.uuidString.lowercased()),
                                                 packageName: Self.packageName(manifest.name), frameworkVersion: framework,
                                                 extraFiles: vendored).map(OrbitPublishOperation.File.init)
        operation.stage = .prepared
        try save(operation)
    }

    private func create(_ operation: inout OrbitPublishOperation) async throws {
        if operation.stage == .createSent, let found = try await findCreated(operation) {
            operation.executorAppID = found.id
            operation.slug = found.slug
            operation.chosenName = found.name
            operation.stage = .created
            try save(operation)
            return
        }
        var attempt = Self.attempt(of: operation)
        while attempt <= Self.maxNameAttempts {
            let name = Self.name(operation.name, attempt: attempt)
            operation.chosenName = name
            operation.stage = .createSent
            try save(operation)
            do {
                let app = try await apps.create(name: name, files: operation.sourceFiles)
                operation.executorAppID = app.id
                operation.slug = app.slug
                operation.stage = .created
                try save(operation)
                return
            } catch let error as ExecutorError where error.failure?.kind == .nameTaken {
                attempt += 1
                operation.stage = .prepared
            }
        }
        throw OrbitPublishError.failed("No free name for “\(operation.name)”.")
    }

    /// The app a lost create made: an `orbit-` app named like this operation whose `orbit.json` carries its publishID.
    private func findCreated(_ operation: OrbitPublishOperation) async throws -> ExecutorApp? {
        let base = Self.namePrefix + operation.name
        let publishID = operation.id.uuidString.lowercased()
        for app in try await apps.list() where OrbitPackage.isOrbitSlug(app.slug) && app.name.hasPrefix(base) {
            let source = try await apps.workingSource(app: app.id)
            guard let orbit = source.files.first(where: { $0.path == OrbitPackage.orbitJSONPath }),
                  let json = try? JSONValue.decode(Data(orbit.content.utf8)) else { continue }
            if json["package"]?["publishID"]?.string?.lowercased() == publishID { return app }
        }
        return nil
    }

    static func name(_ name: String, attempt: Int) -> String {
        namePrefix + name + (attempt > 1 ? " \(attempt)" : "")
    }

    private static func attempt(of operation: OrbitPublishOperation) -> Int {
        guard let chosen = operation.chosenName else { return 1 }
        let suffix = chosen.dropFirst((namePrefix + operation.name).count).trimmingCharacters(in: .whitespaces)
        return Int(suffix) ?? 1
    }

    /// package.json's name: lowercase ASCII letters, digits and dashes.
    static func packageName(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let slug = folded.unicodeScalars.map { $0.isASCII && CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        return "orbit-" + (slug.isEmpty ? "app" : slug)
    }

    // MARK: Edit

    private func prepareEdit(_ operation: inout OrbitPublishOperation) async throws {
        guard var manifest = operation.manifest, let app = operation.executorAppID else {
            throw OrbitPublishError.failed("The draft has no manifest.")
        }
        let active = try await apps.deployedSource(app: app)
        let working = try await apps.workingSource(app: app)
        // The edit started from the deployment the phone ran; anything newer in Executor is a change elsewhere.
        if let started = operation.baseDeployment, started != active.id { throw OrbitPublishError.changedElsewhere }
        if let started = operation.baseCommit, started != active.sourceCommit { throw OrbitPublishError.changedElsewhere }
        guard let base = active.sourceCommit, base == working.commit else { throw OrbitPublishError.changedElsewhere }
        guard !OrbitAppTraits(files: working.files).needsT3 else { throw OrbitPublishError.needsT3 }
        let current = try Self.currentPackage(working.files, id: manifest.id)
        manifest = Self.keepingDroppedFields(manifest, from: current.manifest)
        let (page, vendored) = try await vendor(manifest, existing: working.files)
        let kept = working.files.filter { file in
            ![OrbitPackage.orbitJSONPath, OrbitPackage.htmlPath].contains(file.path) && !file.path.hasPrefix(OrbitPackage.vendorPrefix)
        }
        var framework = ""
        if !kept.contains(where: { $0.path == OrbitPackage.packageJSONPath }) { framework = try await apps.frameworkRelease() }
        operation.files = try OrbitPackage.split(page, metadata: current.metadata, packageName: Self.packageName(manifest.name),
                                                 frameworkVersion: framework, extraFiles: kept + vendored)
            .map(OrbitPublishOperation.File.init)
        operation.baseCommit = base
        operation.baseDeployment = active.id
        operation.stage = .prepared
        try save(operation)
    }

    private func commit(_ operation: inout OrbitPublishOperation) async throws {
        guard let app = operation.executorAppID, let base = operation.baseCommit else { throw OrbitPublishError.failed("No base.") }
        // Every run checks the base again: a draft resumed later must not overwrite a newer version.
        let active = try await apps.deployedSource(app: app)
        guard active.id == operation.baseDeployment, active.sourceCommit == base else { throw OrbitPublishError.changedElsewhere }
        let working = try await apps.workingSource(app: app)
        if working.commit != base {
            // The answer of our commit may be lost: only exactly our files make it ours.
            guard operation.stage == .commitSent, Self.sameFiles(working.files, operation.sourceFiles) else {
                throw OrbitPublishError.changedElsewhere
            }
            operation.commit = working.commit
            operation.stage = .committed
            try save(operation)
            return
        }
        operation.stage = .commitSent
        try save(operation)
        let result = try await apps.commit(app: app, expected: base, files: operation.sourceFiles, message: "Orbit: \(operation.name)")
        operation.commit = result.commit
        operation.stage = .committed
        try save(operation)
    }

    /// The same file set, whatever the order.
    static func sameFiles(_ lhs: [ExecutorSourceFile], _ rhs: [ExecutorSourceFile]) -> Bool {
        lhs.sorted { $0.path < $1.path } == rhs.sorted { $0.path < $1.path }
    }

    /// The manifest and metadata of a working branch, read from `orbit.json` and `ui/index.html` only.
    static func currentPackage(_ files: [ExecutorSourceFile], id: String) throws -> OrbitPackage.Assembled {
        try OrbitPackage.assemble(files.filter { [OrbitPackage.orbitJSONPath, OrbitPackage.htmlPath].contains($0.path) }, id: id)
    }

    /// The generator writes the page or layout; it drops widgets and state it didn't touch. They come back from the
    /// current version, with the data keys they read.
    static func keepingDroppedFields(_ manifest: MiniAppManifest, from current: MiniAppManifest) -> MiniAppManifest {
        var merged = manifest
        if merged.widgets.families.isEmpty, !current.widgets.families.isEmpty {
            merged.widgets = current.widgets
            for key in current.dataBindings where !merged.dataBindings.contains(key) { merged.dataBindings.append(key) }
        }
        if merged.state == nil { merged.state = current.state }
        if merged.summary == nil { merged.summary = current.summary }
        if merged.layout == .empty, current.layout != .empty {
            // The watch and older Orbit builds show the layout; a web edit keeps it.
            merged.layout = current.layout
            for key in current.dataBindings where !merged.dataBindings.contains(key) { merged.dataBindings.append(key) }
        }
        return merged
    }

    // MARK: Vendoring

    /// The page with its `https` scripts and styles downloaded into `ui/public/vendor/`. Files of `existing` under
    /// `vendor/` that the page still loads are kept as they are and not downloaded again; others are dropped.
    private func vendor(_ manifest: MiniAppManifest, existing: [ExecutorSourceFile] = []) async throws
        -> (MiniAppManifest, [ExecutorSourceFile]) {
        guard var web = manifest.web else { return (manifest, []) }
        let plan = OrbitPackage.planVendoring(html: web.html)
        let old = existing.filter { $0.path.hasPrefix(OrbitPackage.vendorPrefix) }
        var files: [ExecutorSourceFile] = []
        for item in plan.downloads {
            if let kept = old.first(where: { $0.path == item.path }) {
                files.append(kept)
            } else {
                files.append(.text(path: item.path, content: try await download(item.url)))
            }
        }
        for file in old where !files.contains(where: { $0.path == file.path }) {
            if let served = OrbitPackage.servedPath(file.path), plan.html.contains(served) { files.append(file) }
        }
        web.html = plan.html
        var page = manifest
        page.web = web
        return (page, files)
    }
}
