import Foundation
import Testing

final class FakeAppsServer: ExecutorToolCalling, @unchecked Sendable {
    struct Version {
        var id: String
        var commit: String?
        var files: [ExecutorSourceFile]
    }

    struct App {
        var id: String
        var slug: String
        var name: String
        var commit: String
        var files: [ExecutorSourceFile]
        var versions: [Version] = []
        var active: String?

        var json: JSONValue {
            ["id": .string(id), "slug": .string(slug), "name": .string(name), "activeVersion": active.map(JSONValue.string) ?? .null]
        }
    }

    private let lock = NSLock()
    private(set) var apps: [App] = []
    private(set) var calls: [String] = []
    private var counter = 0
    var failBefore: [String: ExecutorError] = [:]
    var loseAnswer: Set<String> = []
    /// Like Executor, a deploy of files records no source commit.
    var fileDeploysRecordNoCommit = false

    func call(_ path: String, input: JSONValue) async throws -> ExecutorToolResult {
        try lock.withLock {
            calls.append(path)
            if let error = failBefore.removeValue(forKey: path) { throw error }
            let value = try handle(path, input)
            if loseAnswer.remove(path) != nil { throw ExecutorError.network("The connection was lost.") }
            return .value(value)
        }
    }

    func resume(_ approval: ExecutorApproval, decision: ExecutorApproval.Decision) async throws -> ExecutorToolResult {
        .value(.null)
    }

    func app(slug: String) -> App? { lock.withLock { apps.first { $0.slug == slug } } }

    @discardableResult
    func addApp(name: String, files: [ExecutorSourceFile]) -> App {
        lock.withLock {
            let id = nextApp(name: name, files: files)
            _ = deployLocked(index: apps.firstIndex { $0.id == id }!, files: files)
            return apps.first { $0.id == id }!
        }
    }

    func push(slug: String, files: [ExecutorSourceFile]) {
        lock.withLock {
            let index = apps.firstIndex { $0.slug == slug }!
            _ = deployLocked(index: index, files: files)
        }
    }

    func commitOnly(slug: String, files: [ExecutorSourceFile]) {
        lock.withLock {
            let index = apps.firstIndex { $0.slug == slug }!
            apps[index].files = files
            apps[index].commit = nextCommit()
        }
    }

    func removeApp(slug: String) {
        lock.withLock { apps.removeAll { $0.slug == slug } }
    }

    private func nextCommit() -> String {
        counter += 1
        return String(format: "%040d", counter)
    }

    private func nextApp(name: String, files: [ExecutorSourceFile]) -> String {
        counter += 1
        let id = "app_" + UUID().uuidString.lowercased()
        let slug = name.replacingOccurrences(of: "Orbit · ", with: "orbit-").lowercased().replacingOccurrences(of: " ", with: "-")
        apps.append(App(id: id, slug: slug, name: name, commit: nextCommit(), files: files))
        return id
    }

    private func deployLocked(index: Int, files: [ExecutorSourceFile]?) -> Version {
        if let files {
            apps[index].files = files
            apps[index].commit = nextCommit()
        }
        counter += 1
        let commit = files != nil && fileDeploysRecordNoCommit ? nil : apps[index].commit
        let version = Version(id: "dpl_\(counter)", commit: commit, files: apps[index].files)
        apps[index].versions.append(version)
        apps[index].active = version.id
        return version
    }

    private func index(_ input: JSONValue) throws -> Int {
        guard let id = input["path"]?["app"]?.string, let index = apps.firstIndex(where: { $0.id == id || $0.slug == id }) else {
            throw ExecutorError.failed(ExecutorFailure(status: 404, code: "AppNotFound", message: "No such app"))
        }
        return index
    }

    private func handle(_ path: String, _ input: JSONValue) throws -> JSONValue {
        typealias Tool = ExecutorAppsClient.Tool
        switch path {
        case Tool.context: return ["slug": "hrudek"]
        case Tool.list: return .array(apps.map(\.json))
        case Tool.frameworkRelease: return ["version": "0.0.1-beta.153"]
        case Tool.create:
            let name = input["body"]?["name"]?.string ?? ""
            if apps.contains(where: { $0.name == name }) {
                throw ExecutorError.failed(ExecutorFailure(status: 409, code: "AppNameTaken", message: "\(name) is taken"))
            }
            let id = nextApp(name: name, files: try ExecutorSourceFile.files(input["body"]?["files"]))
            return apps.first { $0.id == id }!.json
        case Tool.workingSource:
            let app = apps[try index(input)]
            return ["revision": ["commit": .string(app.commit)], "canEdit": true, "files": .array(app.files.map(\.json))]
        case Tool.deployedSource:
            let app = apps[try index(input)]
            let id = input["query"]?["version"]?.string ?? app.active
            guard let version = app.versions.first(where: { $0.id == id }) else { throw ExecutorError.server(404) }
            return ["id": .string(version.id), "sourceCommit": version.commit.map(JSONValue.string) ?? .null,
                    "files": .array(version.files.map(\.json))]
        case Tool.commit:
            let index = try index(input)
            guard input["body"]?["expected"]?.string == apps[index].commit else {
                throw ExecutorError.failed(ExecutorFailure(status: 409, code: "SourceError", reason: "conflict", message: "stale"))
            }
            apps[index].files = try ExecutorSourceFile.files(input["body"]?["files"])
            apps[index].commit = nextCommit()
            return ["revision": ["commit": .string(apps[index].commit)]]
        case Tool.deploy:
            let index = try index(input)
            let files = input["body"]?["files"] != nil ? try ExecutorSourceFile.files(input["body"]?["files"]) : nil
            if let commit = input["body"]?["commit"]?.string, commit != apps[index].commit { throw ExecutorError.server(409) }
            let version = deployLocked(index: index, files: files)
            return ["app": apps[index].json, "version": ["id": .string(version.id), "sourceCommit": version.commit.map(JSONValue.string) ?? .null]]
        case Tool.versions:
            return .array(apps[try index(input)].versions.reversed().map { ["id": .string($0.id), "createdAt": "2026-12-15", "fileCount": .int($0.files.count)] })
        case Tool.activate:
            let index = try index(input)
            guard input["body"]?["expectedVersion"]?.string == apps[index].active else {
                throw ExecutorError.failed(ExecutorFailure(status: 409, code: "AppVersionChanged", message: "changed"))
            }
            apps[index].active = input["body"]?["version"]?.string
            return apps[index].json
        case Tool.remove:
            apps.remove(at: try index(input))
            return ["removed": true]
        default:
            throw ExecutorError.toolFailed("unknown tool \(path)")
        }
    }
}

struct FakePhone {
    let root = Fixtures.temporaryDirectory()
    let server = FakeAppsServer()
    var downloads: @Sendable (URL) async throws -> String = { url in "/* \(url.lastPathComponent) */" }

    var store: OrbitAppStore {
        OrbitAppStore(directory: root.appending(path: "OrbitApps"), manifests: MiniAppStore(directory: root.appending(path: "MiniApps")))
    }

    var operations: OrbitPublishStore { OrbitPublishStore(directory: root.appending(path: "OrbitPublish")) }

    func syncer() -> OrbitAppSyncer {
        OrbitAppSyncer(apps: ExecutorAppsClient(client: server), store: store,
                       traits: OrbitAppTraitsStore(url: root.appending(path: "traits.json")))
    }

    func publisher(_ syncer: OrbitAppSyncer? = nil) -> OrbitPublisher {
        let syncer = syncer ?? self.syncer()
        return OrbitPublisher(apps: syncer.apps, syncer: syncer, operations: operations, download: downloads)
    }

    static func webApp(name: String = "Water", html: String = "<!DOCTYPE html><html><body><p>1</p></body></html>") throws -> MiniAppManifest {
        var manifest = try MiniAppManifest.decode(Data(#"""
        {"formatVersion":2,"id":"water","name":"Water","symbol":"drop","tint":"blue","version":1,"dataBindings":[],
         "widgets":{},"web":{"bridgeVersion":1,"html":"x"}}
        """#.utf8))
        manifest.name = name
        manifest.web?.html = html
        return manifest
    }

    static func package(_ manifest: MiniAppManifest, build: String? = nil, extra: [ExecutorSourceFile] = []) throws -> [ExecutorSourceFile] {
        try OrbitPackage.split(manifest, metadata: .init(build: build), packageName: "orbit-x", frameworkVersion: "1", extraFiles: extra)
    }
}

struct OrbitAppSyncTests {
    @Test func planInstallsNewAndChangedAppsAndRemovesGoneOnes() {
        let a = "app_fec556c2-2b1d-4a8e-9a43-3f0c2d7e5b11", b = "app_0a1b2c3d-2b1d-4a8e-9a43-3f0c2d7e5b11"
        let c = "app_9e8d7c6b-2b1d-4a8e-9a43-3f0c2d7e5b11"
        func install(_ app: String, _ version: String) -> OrbitInstall {
            OrbitInstall(organization: "hrudek", executorAppID: app, slug: "orbit-x", deploymentID: version)
        }
        let remote = [
            ExecutorApp(id: a, slug: "orbit-new", name: "Orbit · New", activeVersion: "dpl_1"),
            ExecutorApp(id: b, slug: "orbit-same", name: "Orbit · Same", activeVersion: "dpl_2"),
            ExecutorApp(id: "app_7f6e5d4c-2b1d-4a8e-9a43-3f0c2d7e5b11", slug: "notes", name: "Notes", activeVersion: "dpl_3"),
            ExecutorApp(id: "app_6e5d4c3b-2b1d-4a8e-9a43-3f0c2d7e5b11", slug: "orbit-empty", name: "Orbit · Empty"),
        ]
        let plan = OrbitAppSyncer.plan(remote: remote, installed: [
            OrbitPackage.orbitID(executorAppID: b)!: install(b, "dpl_2"),
            OrbitPackage.orbitID(executorAppID: c)!: install(c, "dpl_9"),
        ])
        #expect(plan.install.map(\.id) == [a])
        #expect(plan.remove == [OrbitPackage.orbitID(executorAppID: c)!])

        let changed = OrbitAppSyncer.plan(remote: [ExecutorApp(id: b, slug: "orbit-same", name: "x", activeVersion: "dpl_5")],
                                          installed: [OrbitPackage.orbitID(executorAppID: b)!: install(b, "dpl_2")])
        #expect(changed.install.map(\.id) == [b])
    }

    @Test func syncInstallsUpdatesSkipsInvalidAndRemoves() async throws {
        let phone = FakePhone()
        let server = phone.server
        let syncer = phone.syncer()
        let water = server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        server.addApp(name: "Notes", files: [.text(path: "index.ts", content: "x")])
        let orbitID = try #require(OrbitPackage.orbitID(executorAppID: water.id))

        var report = try await syncer.sync()
        #expect(report.installed == [orbitID])
        #expect(phone.store.current(orbitID)?.manifest.name == "Water")
        #expect(phone.store.manifests.manifest(id: orbitID)?.id == orbitID)

        let sources = server.calls.filter { $0 == ExecutorAppsClient.Tool.deployedSource }.count
        report = try await syncer.sync()
        #expect(report == OrbitSyncReport())
        #expect(server.calls.filter { $0 == ExecutorAppsClient.Tool.deployedSource }.count == sources)

        server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Water 2")))
        report = try await syncer.sync()
        #expect(report.installed == [orbitID])
        #expect(phone.store.current(orbitID)?.manifest.name == "Water 2")

        server.push(slug: "orbit-water", files: [.text(path: "index.ts", content: "x")])
        report = try await syncer.sync()
        #expect(report.skipped.map(\.id) == [orbitID])
        #expect(phone.store.current(orbitID)?.manifest.name == "Water 2")
        let afterSkip = server.calls.filter { $0 == ExecutorAppsClient.Tool.deployedSource }.count
        #expect(try await syncer.sync().skipped.isEmpty)
        #expect(server.calls.filter { $0 == ExecutorAppsClient.Tool.deployedSource }.count == afterSkip)

        server.removeApp(slug: "orbit-water")
        report = try await syncer.sync()
        #expect(report.removed == [orbitID])
        #expect(phone.store.current(orbitID) == nil)
        #expect(phone.store.manifests.manifest(id: orbitID) == nil)
    }

    @Test func aTransientFailureIsRetriedOnTheNextSync() async throws {
        let phone = FakePhone()
        let syncer = phone.syncer()
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        let orbitID = try #require(OrbitPackage.orbitID(executorAppID: app.id))
        phone.server.failBefore[ExecutorAppsClient.Tool.deployedSource] = .network("offline")
        let report = try await syncer.sync()
        #expect(report.failed.map(\.id) == [orbitID])
        #expect(report.skipped.isEmpty)
        #expect(try await syncer.sync().installed == [orbitID])
    }

    @Test func aFailedListThrowsAndKeepsEverything() async throws {
        let phone = FakePhone()
        let syncer = phone.syncer()
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        _ = try await syncer.sync()
        phone.server.failBefore[ExecutorAppsClient.Tool.list] = .network("offline")
        await #expect(throws: ExecutorError.network("offline")) { try await syncer.sync() }
        #expect(phone.store.current(OrbitPackage.orbitID(executorAppID: app.id)!) != nil)
    }

    @Test func traitsSendEditsOfServerToolAppsToT3() throws {
        let stub = try FakePhone.package(FakePhone.webApp())
        #expect(!OrbitAppTraits(files: stub).needsT3)
        #expect(!OrbitAppTraits(files: stub + [.text(path: "ui/public/vendor/a.js", content: "x")]).needsT3)
        #expect(OrbitAppTraits(files: stub + [.text(path: "ui/public/app.js", content: "x")]).needsT3)
        let tools = stub.map { $0.path == "index.ts" ? .text(path: "index.ts", content: "export default defineApp({ tools })") : $0 }
        #expect(OrbitAppTraits(files: tools).needsT3)
    }
}

struct OrbitPublishTests {
    @Test func aNewAppIsCreatedDeployedAndInstalled() async throws {
        let phone = FakePhone()
        let page = "<!DOCTYPE html><html><head><script src=\"https://cdn.example.com/chart.js\"></script></head><body></body></html>"
        let installed = try await phone.publisher().publishNew(FakePhone.webApp(html: page))
        let app = try #require(phone.server.app(slug: "orbit-water"))
        #expect(app.name == "Orbit · Water")
        #expect(installed.orbitID == OrbitPackage.orbitID(executorAppID: app.id))
        #expect(installed.manifest.id == installed.orbitID)
        #expect(installed.install.deploymentID == app.active)
        #expect(installed.publicFiles.keys.contains { $0.hasPrefix("/vendor/") })
        #expect(installed.manifest.web?.html.contains("https://cdn.example.com") == false)
        #expect(installed.metadata.publishID != nil)
        #expect(phone.operations.all().isEmpty)
    }

    @Test func aTakenNameGetsANumber() async throws {
        let phone = FakePhone()
        phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        phone.server.addApp(name: "Orbit · Water 2", files: try FakePhone.package(FakePhone.webApp()))
        let installed = try await phone.publisher().publishNew(FakePhone.webApp())
        #expect(installed.install.slug == "orbit-water-3")
    }

    @Test func aLostCreateAnswerFindsTheAppByPublishID() async throws {
        let phone = FakePhone()
        phone.server.loseAnswer = [ExecutorAppsClient.Tool.create]
        let publisher = phone.publisher()
        await #expect(throws: OrbitPublishError.self) { try await publisher.publishNew(FakePhone.webApp()) }
        let draft = try #require(phone.operations.all().first)
        #expect(draft.stage == .createSent)
        _ = try await publisher.run(draft.id)
        #expect(phone.server.apps.count == 1)
        #expect(phone.server.calls.filter { $0 == ExecutorAppsClient.Tool.create }.count == 1)
        #expect(phone.operations.all().isEmpty)
    }

    @Test(arguments: [ExecutorAppsClient.Tool.frameworkRelease, ExecutorAppsClient.Tool.create, ExecutorAppsClient.Tool.deploy,
                      ExecutorAppsClient.Tool.deployedSource])
    func offlineKeepsADraftThatTheNextSyncPublishes(_ tool: String) async throws {
        let phone = FakePhone()
        phone.server.failBefore[tool] = .network("offline")
        let publisher = phone.publisher()
        do {
            _ = try await publisher.publishNew(FakePhone.webApp())
            Issue.record("expected a pending draft")
        } catch let error as OrbitPublishError {
            #expect(error == .pending(ExecutorError.network("offline").errorDescription ?? ""))
            #expect(error.errorDescription == "Not saved – retrying.")
        }
        #expect(phone.operations.all().count == 1)
        let installed = await phone.publisher().resumeAll()
        #expect(installed.count == 1)
        #expect(phone.server.apps.count == 1)
        #expect(phone.server.apps.first?.versions.count == 1)
        #expect(phone.operations.all().isEmpty)
    }

    @Test func resumesAfterEachStageWithoutRepeatingIt() async throws {
        for lost in [ExecutorAppsClient.Tool.deploy, ExecutorAppsClient.Tool.deployedSource] {
            let phone = FakePhone()
            phone.server.loseAnswer = [lost]
            await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishNew(FakePhone.webApp()) }
            #expect(await phone.publisher().resumeAll().count == 1)
            #expect(phone.server.apps.count == 1)
            #expect(phone.server.calls.filter { $0 == ExecutorAppsClient.Tool.create }.count == 1)
            #expect(phone.server.apps.first?.versions.count == 1)
        }
    }

    func installedWithWidgets(_ phone: FakePhone, extra: [ExecutorSourceFile] = []) async throws -> (OrbitInstalledApp, String) {
        var manifest = try FakePhone.webApp()
        manifest.widgets = try Fixtures.stepsManifest().widgets
        manifest.dataBindings = try Fixtures.stepsManifest().dataBindings
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(manifest, extra: extra))
        _ = try await phone.syncer().sync()
        let orbitID = try #require(OrbitPackage.orbitID(executorAppID: app.id))
        return (try #require(phone.store.current(orbitID)), orbitID)
    }

    @Test func anEditKeepsForeignFilesAndWidgets() async throws {
        let phone = FakePhone()
        let readme = ExecutorSourceFile.text(path: "README.md", content: "notes")
        let (installed, orbitID) = try await installedWithWidgets(phone, extra: [readme, .text(path: "ui/public/vendor/old.js", content: "old")])
        var edited = try FakePhone.webApp(name: "Water", html: "<!DOCTYPE html><html><body><p>2</p></body></html>")
        edited.id = orbitID
        #expect(edited.widgets.families.isEmpty)
        let result = try await phone.publisher().publishEdit(edited, orbitID: orbitID)
        #expect(result.manifest.web?.html.contains("<p>2</p>") == true)
        #expect(result.manifest.widgets == installed.manifest.widgets)
        #expect(result.install.deploymentID != installed.install.deploymentID)
        let files = try #require(phone.server.app(slug: "orbit-water")).files
        #expect(files.contains(readme))
        #expect(!files.contains { $0.path == "ui/public/vendor/old.js" })
    }

    @Test func anEditOfAnAppChangedElsewhereKeepsADraft() async throws {
        let phone = FakePhone()
        let (_, orbitID) = try await installedWithWidgets(phone)
        phone.server.commitOnly(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Other")))
        var edited = try FakePhone.webApp()
        edited.id = orbitID
        await #expect(throws: OrbitPublishError.changedElsewhere) { try await phone.publisher().publishEdit(edited, orbitID: orbitID) }
        let draft = try #require(phone.operations.all().first)
        #expect(draft.blocked == .changedElsewhere)
        #expect(await phone.publisher().resumeAll().isEmpty)
        #expect(phone.server.calls.filter { $0 == ExecutorAppsClient.Tool.commit }.isEmpty)
    }

    @Test func anEditOfAnAppDeployedFromFilesBuildsOnTheWorkingSource() async throws {
        let phone = FakePhone()
        phone.server.fileDeploysRecordNoCommit = true
        let (installed, orbitID) = try await installedWithWidgets(phone)
        #expect(installed.install.sourceCommit == nil)
        var edited = try FakePhone.webApp(html: "<!DOCTYPE html><html><body><p>2</p></body></html>")
        edited.id = orbitID
        let result = try await phone.publisher().publishEdit(edited, orbitID: orbitID)
        #expect(result.manifest.web?.html.contains("<p>2</p>") == true)
        #expect(result.install.sourceCommit != nil)
        #expect(phone.operations.all().isEmpty)
    }

    @Test func anEditOfAnAppDeployedFromOtherFilesKeepsADraft() async throws {
        let phone = FakePhone()
        phone.server.fileDeploysRecordNoCommit = true
        let (_, orbitID) = try await installedWithWidgets(phone)
        phone.server.commitOnly(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Other")))
        var edited = try FakePhone.webApp()
        edited.id = orbitID
        await #expect(throws: OrbitPublishError.changedElsewhere) { try await phone.publisher().publishEdit(edited, orbitID: orbitID) }
        #expect(phone.operations.all().first?.blocked == .changedElsewhere)
        #expect(phone.server.calls.filter { $0 == ExecutorAppsClient.Tool.commit }.isEmpty)
    }

    @Test func aDraftBlockedByAFileDeployPublishesOnRetry() async throws {
        let phone = FakePhone()
        phone.server.fileDeploysRecordNoCommit = true
        let (installed, orbitID) = try await installedWithWidgets(phone)
        var edited = try FakePhone.webApp(html: "<!DOCTYPE html><html><body><p>4</p></body></html>")
        edited.id = orbitID
        var draft = try phone.publisher().saveDraft(edited, orbitID: orbitID, organization: "hrudek")
        draft.blocked = .changedElsewhere
        try phone.operations.save(draft)
        let result = try await phone.publisher().retry(draft.id)
        #expect(result.manifest.web?.html.contains("<p>4</p>") == true)
        #expect(result.install.deploymentID != installed.install.deploymentID)
    }

    @Test func aNewAppIsDeployedFromItsCommit() async throws {
        let phone = FakePhone()
        phone.server.fileDeploysRecordNoCommit = true
        let installed = try await phone.publisher().publishNew(FakePhone.webApp())
        let app = try #require(phone.server.apps.first)
        #expect(installed.install.sourceCommit == app.commit)
    }

    @Test func aCommitConflictKeepsADraft() async throws {
        let phone = FakePhone()
        let (_, orbitID) = try await installedWithWidgets(phone)
        phone.server.failBefore[ExecutorAppsClient.Tool.commit] = .failed(ExecutorFailure(status: 409, code: "SourceError", reason: "conflict",
                                                                                           message: "stale"))
        var edited = try FakePhone.webApp()
        edited.id = orbitID
        await #expect(throws: OrbitPublishError.changedElsewhere) { try await phone.publisher().publishEdit(edited, orbitID: orbitID) }
        #expect(phone.operations.all().first?.blocked == .changedElsewhere)
    }

    @Test func aLostCommitAnswerIsRecognized() async throws {
        let phone = FakePhone()
        let (_, orbitID) = try await installedWithWidgets(phone)
        phone.server.loseAnswer = [ExecutorAppsClient.Tool.commit]
        var edited = try FakePhone.webApp(html: "<!DOCTYPE html><html><body><p>3</p></body></html>")
        edited.id = orbitID
        await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishEdit(edited, orbitID: orbitID) }
        #expect(await phone.publisher().resumeAll().map(\.orbitID) == [orbitID])
        #expect(phone.store.current(orbitID)?.manifest.web?.html.contains("<p>3</p>") == true)
    }

    @Test func anAppWithOwnPublicFilesGoesToT3() async throws {
        let phone = FakePhone()
        let (_, orbitID) = try await installedWithWidgets(phone, extra: [.text(path: "ui/public/app.js", content: "x")])
        var edited = try FakePhone.webApp()
        edited.id = orbitID
        await #expect(throws: OrbitPublishError.needsT3) { try await phone.publisher().publishEdit(edited, orbitID: orbitID) }
        #expect(phone.operations.all().isEmpty)
    }

    @Test func rollbackActivatesAnEarlierVersionIfTheInstalledOneIsStillActive() async throws {
        let phone = FakePhone()
        let syncer = phone.syncer()
        let (first, orbitID) = try await installedWithWidgets(phone)
        phone.server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "New")))
        _ = try await syncer.sync()
        let current = try #require(phone.store.current(orbitID))
        let versions = try await syncer.apps.versions(app: current.install.executorAppID)
        #expect(versions.map(\.id) == [current.install.deploymentID, first.install.deploymentID])
        let app = try await syncer.apps.activate(app: current.install.executorAppID, version: first.install.deploymentID,
                                                 expectedVersion: current.install.deploymentID)
        try await syncer.install(app, version: first.install.deploymentID)
        #expect(phone.store.current(orbitID)?.manifest.name == "Water")
        await #expect(throws: ExecutorError.self) {
            _ = try await syncer.apps.activate(app: current.install.executorAppID, version: current.install.deploymentID,
                                               expectedVersion: current.install.deploymentID)
        }
    }

    @Test func aT3BuildIsDetectedByItsFullBuildID() async throws {
        let phone = FakePhone()
        let build = UUID()
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp(),
                                                                                          build: AgentBuildPrompt.source(buildID: build)))
        _ = try await phone.syncer().sync()
        let installed = try #require(phone.store.current(OrbitPackage.orbitID(executorAppID: app.id)!))
        #expect(installed.metadata.build == build.uuidString.lowercased())
    }

    @Test func packageNamesAreASCII() {
        #expect(OrbitPublisher.packageName("Water & Tea") == "orbit-water-tea")
        #expect(OrbitPublisher.packageName("Übersicht") == "orbit-ubersicht")
        #expect(OrbitPublisher.name("Water", attempt: 1) == "Orbit · Water")
        #expect(OrbitPublisher.name("Water", attempt: 3) == "Orbit · Water 3")
    }
}

final class DownloadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var urls: [URL] = []

    var download: @Sendable (URL) async throws -> String {
        { [self] url in
            lock.withLock { urls.append(url) }
            return "/* \(url.lastPathComponent) */"
        }
    }
}

struct OrbitPublishFixRoundTests {
    func installed(_ phone: FakePhone, _ manifest: MiniAppManifest, extra: [ExecutorSourceFile] = []) async throws -> String {
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(manifest, extra: extra))
        _ = try await phone.syncer().sync()
        return try #require(OrbitPackage.orbitID(executorAppID: app.id))
    }

    func edit(_ orbitID: String, html: String = "<!DOCTYPE html><html><body><p>2</p></body></html>") throws -> MiniAppManifest {
        var manifest = try FakePhone.webApp(html: html)
        manifest.id = orbitID
        return manifest
    }

    @Test func anOfflineEditResumedAfterANewerDeployIsAConflict() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone, FakePhone.webApp())
        try phone.publisher().saveDraft(edit(orbitID), orbitID: orbitID, organization: nil)
        phone.server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Other")))
        #expect(await phone.publisher().resumeAll().isEmpty)
        #expect(phone.operations.all().first?.blocked == .changedElsewhere)
        #expect(!phone.server.calls.contains(ExecutorAppsClient.Tool.commit))
        #expect(phone.server.app(slug: "orbit-water")?.versions.count == 2)
    }

    @Test func aPreparedEditResumedAfterANewerDeployIsAConflict() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone, FakePhone.webApp())
        phone.server.failBefore[ExecutorAppsClient.Tool.commit] = .network("offline")
        await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID) }
        phone.server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Other")))
        #expect(await phone.publisher().resumeAll().isEmpty)
        #expect(phone.operations.all().first?.blocked == .changedElsewhere)
        #expect(phone.store.current(orbitID)?.manifest.name == "Water")
        #expect(phone.server.app(slug: "orbit-water")?.files.contains { $0.path == "orbit.json" && $0.content.contains("Other") } == true)
    }

    @Test func anEditKeepsTheVendoredFilesThePageStillLoads() async throws {
        let counter = DownloadCounter()
        var phone = FakePhone()
        phone.downloads = counter.download
        let cdn = "https://cdn.example.com/chart.js"
        let page = "<!DOCTYPE html><html><head><script src=\"\(cdn)\"></script></head><body></body></html>"
        let created = try await phone.publisher().publishNew(FakePhone.webApp(html: page))
        #expect(counter.urls == [URL(string: cdn)!])
        let vendored = try #require(created.publicFiles.keys.first { $0.hasPrefix("/vendor/") })

        var result = try await phone.publisher().publishEdit(edit(created.orbitID, html: page), orbitID: created.orbitID)
        #expect(result.publicFiles[vendored] != nil)
        #expect(result.manifest.web?.html.contains(vendored) == true)
        #expect(counter.urls.count == 1)

        let rewritten = "<!DOCTYPE html><html><head><script src=\"\(vendored)\"></script></head><body></body></html>"
        result = try await phone.publisher().publishEdit(edit(created.orbitID, html: rewritten), orbitID: created.orbitID)
        #expect(result.publicFiles[vendored] != nil)

        result = try await phone.publisher().publishEdit(edit(created.orbitID), orbitID: created.orbitID)
        #expect(result.publicFiles[vendored] == nil)
        #expect(counter.urls.count == 1)
    }

    @Test func retryAfterACommitConflictPublishes() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone, FakePhone.webApp())
        phone.server.failBefore[ExecutorAppsClient.Tool.commit] = .failed(ExecutorFailure(status: 409, code: "SourceError", reason: "conflict",
                                                                                           message: "stale"))
        await #expect(throws: OrbitPublishError.changedElsewhere) { try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID) }
        let draft = try #require(phone.operations.all().first)
        let result = try await phone.publisher().retry(draft.id)
        #expect(result.manifest.web?.html.contains("<p>2</p>") == true)
        #expect(phone.operations.all().isEmpty)
    }

    @Test func aLostCommitFollowedByAnotherWriterIsAConflict() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone, FakePhone.webApp())
        phone.server.loseAnswer = [ExecutorAppsClient.Tool.commit]
        await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID) }
        let ours = try #require(phone.server.app(slug: "orbit-water")).files
        phone.server.commitOnly(slug: "orbit-water", files: ours + [.text(path: "notes.md", content: "someone else")])
        #expect(await phone.publisher().resumeAll().isEmpty)
        #expect(phone.operations.all().first?.blocked == .changedElsewhere)
        #expect(phone.server.app(slug: "orbit-water")?.versions.count == 1)
    }

    @Test func aWebEditKeepsTheLayoutForTheWatch() async throws {
        var manifest = try FakePhone.webApp()
        let steps = try Fixtures.stepsManifest()
        manifest.layout = steps.layout
        manifest.dataBindings = steps.dataBindings
        manifest.summary = "Water today"
        let phone = FakePhone()
        let orbitID = try await installed(phone, manifest)
        let result = try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID)
        #expect(result.manifest.layout == steps.layout)
        #expect(result.manifest.summary == "Water today")
        #expect(Set(steps.dataBindings).isSubset(of: Set(result.manifest.dataBindings)))
    }

    @Test func aDraftOfAnotherAccountIsNeverPublished() async throws {
        let phone = FakePhone()
        let draft = try phone.publisher().saveDraft(FakePhone.webApp(), orbitID: nil, organization: "someone-else")
        #expect(await phone.publisher().resumeAll().isEmpty)
        await #expect(throws: OrbitPublishError.otherAccount) { try await phone.publisher().run(draft.id) }
        #expect(phone.server.apps.isEmpty)
        #expect(phone.operations.all().first?.blocked == nil)
        let mine = try phone.publisher().saveDraft(FakePhone.webApp(name: "Tea"), orbitID: nil, organization: "hrudek")
        _ = try await phone.publisher().run(mine.id)
        #expect(phone.server.app(slug: "orbit-tea") != nil)
    }
}

struct OrbitPublishFixRoundTwoTests {
    func installed(_ phone: FakePhone) async throws -> String {
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        _ = try await phone.syncer().sync()
        return try #require(OrbitPackage.orbitID(executorAppID: app.id))
    }

    func edit(_ orbitID: String) throws -> MiniAppManifest {
        var manifest = try FakePhone.webApp(html: "<!DOCTYPE html><html><body><p>2</p></body></html>")
        manifest.id = orbitID
        return manifest
    }

    @Test func aSentDeployWhoseCommitIsActiveIsDone() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone)
        phone.server.loseAnswer = [ExecutorAppsClient.Tool.deploy]
        await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID) }
        #expect(await phone.publisher().resumeAll().map(\.orbitID) == [orbitID])
        #expect(phone.server.app(slug: "orbit-water")?.versions.count == 2)
        #expect(phone.store.current(orbitID)?.manifest.web?.html.contains("<p>2</p>") == true)
        #expect(phone.operations.all().isEmpty)
    }

    @Test func aSentDeployThatNeverLandedDeploysAgain() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone)
        phone.server.failBefore[ExecutorAppsClient.Tool.deploy] = .network("offline")
        await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID) }
        #expect(phone.operations.all().first?.deploySent == true)
        #expect(phone.server.app(slug: "orbit-water")?.versions.count == 1)
        #expect(await phone.publisher().resumeAll().map(\.orbitID) == [orbitID])
        #expect(phone.server.app(slug: "orbit-water")?.versions.count == 2)
        #expect(phone.store.current(orbitID)?.manifest.web?.html.contains("<p>2</p>") == true)
        #expect(phone.operations.all().isEmpty)
    }

    @Test func aSentDeployFollowedByAnotherDeployOrRollbackIsAConflict() async throws {
        for rollback in [false, true] {
            let phone = FakePhone()
            let orbitID = try await installed(phone)
            let first = try #require(phone.store.current(orbitID)).install
            phone.server.loseAnswer = [ExecutorAppsClient.Tool.deploy]
            await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID) }
            let ours = try #require(phone.server.app(slug: "orbit-water")?.active)
            if rollback {
                phone.server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Third")))
                let third = try #require(phone.server.app(slug: "orbit-water")?.active)
                _ = try await phone.syncer().apps.activate(app: first.executorAppID, version: ours, expectedVersion: third)
                _ = try await phone.syncer().apps.activate(app: first.executorAppID, version: third, expectedVersion: ours)
            } else {
                phone.server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Third")))
            }
            #expect(await phone.publisher().resumeAll().isEmpty)
            #expect(phone.operations.all().first?.blocked == .changedElsewhere)
            #expect(phone.server.app(slug: "orbit-water")?.versions.count == 3)
        }
    }

    @Test func anEditStartedBeforeASyncConflictsWithTheVersionThatSyncBrought() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone)
        let started = try #require(phone.store.current(orbitID)).install.deploymentID
        phone.server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Other")))
        _ = try await phone.syncer().sync()
        #expect(phone.store.current(orbitID)?.manifest.name == "Other")
        await #expect(throws: OrbitPublishError.changedElsewhere) {
            try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID, base: OrbitEditBase(deployment: started))
        }
        #expect(phone.server.app(slug: "orbit-water")?.versions.count == 2)
        #expect(phone.store.current(orbitID)?.manifest.name == "Other")
    }

    @Test func aResumedInstallNeverReplacesANewerSyncedVersion() async throws {
        let phone = FakePhone()
        let orbitID = try await installed(phone)
        phone.server.failBefore[ExecutorAppsClient.Tool.deployedSource] = .network("offline")
        await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishEdit(edit(orbitID), orbitID: orbitID) }
        phone.server.push(slug: "orbit-water", files: try FakePhone.package(FakePhone.webApp(name: "Newer")))
        _ = try await phone.syncer().sync()
        let newest = try #require(phone.server.app(slug: "orbit-water")?.active)
        _ = await phone.publisher().resumeAll()
        #expect(phone.store.current(orbitID)?.install.deploymentID == newest)
        #expect(phone.store.current(orbitID)?.manifest.name == "Newer")
    }

    @Test func aDraftOfUnknownOrganizationWaitsForSpeichern() async throws {
        let phone = FakePhone()
        phone.server.failBefore[ExecutorAppsClient.Tool.context] = .network("offline")
        await #expect(throws: OrbitPublishError.self) { try await phone.publisher().publishNew(FakePhone.webApp()) }
        let draft = try #require(phone.operations.all().first)
        #expect(draft.organization == nil)
        #expect(await phone.publisher().resumeAll().isEmpty)
        #expect(phone.server.apps.isEmpty)
        let installed = try await phone.publisher().retry(draft.id)
        #expect(installed.install.slug == "orbit-water")
        #expect(phone.operations.all().isEmpty)
    }
}

struct LegacyWipeTests {
    @Test func wipesOldAppsOnceAndKeepsInstalledAppsAndShortcutPins() async throws {
        let phone = FakePhone()
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        _ = try await phone.syncer().sync()
        let orbitID = try #require(OrbitPackage.orbitID(executorAppID: app.id))
        try phone.store.manifests.save(Fixtures.stepsManifest())
        let support = phone.root.appending(path: "Support"), group = phone.root.appending(path: "Group")
        for folder in [support, group] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        for item in LegacyWipe.applicationSupportItems { try Data("x".utf8).write(to: support.appending(path: item)) }
        for item in LegacyWipe.appGroupItems { try Data("x".utf8).write(to: group.appending(path: item)) }
        let defaults = try #require(UserDefaults(suiteName: "wipe-\(UUID())"))
        defaults.set(try JSONEncoder().encode(AppPins(dock: [.miniApp("steps"), .shortcut("maps"), .miniApp(orbitID)])), forKey: AppPins.key)
        let wipe = LegacyWipe(miniApps: phone.store.manifests, installed: phone.store, applicationSupport: support, appGroup: group,
                              defaults: defaults)

        #expect(wipe.run())
        #expect(phone.store.manifests.all().map(\.id) == [orbitID])
        for item in LegacyWipe.applicationSupportItems { #expect(!FileManager.default.fileExists(atPath: support.appending(path: item).path)) }
        for item in LegacyWipe.appGroupItems { #expect(!FileManager.default.fileExists(atPath: group.appending(path: item).path)) }
        #expect(AppPins.favorites(in: defaults) == [.shortcut("maps"), .miniApp(orbitID)])

        try phone.store.manifests.save(Fixtures.stepsManifest())
        #expect(!wipe.run())
        #expect(phone.store.manifests.manifest(id: "steps") != nil)
        try phone.store.manifests.delete(id: "steps")
        wipe.wipe()
        #expect(phone.store.manifests.all().map(\.id) == [orbitID])
        #expect(phone.store.current(orbitID) != nil)
    }
}

struct LocalAppsTests {
    @Test func aLocalAppSurvivesReconcileSyncAndTheRemovalOfSyncedApps() async throws {
        let phone = FakePhone()
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        let orbitID = try #require(OrbitPackage.orbitID(executorAppID: app.id))
        let syncer = phone.syncer()
        let local = LocalApps(miniApps: phone.store.manifests, deployments: phone.store)
        let defaults = try #require(UserDefaults(suiteName: "local-\(UUID())"))
        let wipe = LegacyWipe(miniApps: phone.store.manifests, installed: phone.store, applicationSupport: phone.root, appGroup: phone.root,
                              defaults: defaults)
        #expect(wipe.run())

        let source = try Fixtures.stepsManifest()
        let first = try local.install(source), second = try local.install(source)
        #expect(first.id != second.id && LocalApps.isLocal(first.id) && first.name == source.name)
        #expect(!wipe.run())
        phone.store.reconcile()
        _ = try await syncer.sync()
        #expect(Set(phone.store.manifests.all().map(\.id)) == [first.id, second.id, orbitID])
        phone.server.removeApp(slug: "orbit-water")
        _ = try await syncer.sync()
        #expect(Set(phone.store.manifests.all().map(\.id)) == [first.id, second.id])

        try local.delete(id: first.id)
        #expect(phone.store.manifests.all().map(\.id) == [second.id])
    }

    @Test func onlyAppsWithoutADeploymentAreLocal() async throws {
        let phone = FakePhone()
        let app = phone.server.addApp(name: "Orbit · Water", files: try FakePhone.package(FakePhone.webApp()))
        let orbitID = try #require(OrbitPackage.orbitID(executorAppID: app.id))
        _ = try await phone.syncer().sync()
        let local = LocalApps(miniApps: phone.store.manifests, deployments: phone.store)
        #expect(!local.owns(orbitID))
        #expect(throws: MiniAppFormatError.self) { try local.delete(id: orbitID) }
        #expect(phone.store.manifests.manifest(id: orbitID) != nil)
    }
}
