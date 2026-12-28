import Foundation
import Testing

private enum Apps {
    static let executorID = "app_fec556c2-2b1d-4a8e-9a43-3f0c2d7e5b11"
    static let id = "fec556c2-2b1d-4a8e-9a43-3f0c2d7e5b11"
    static let otherExecutorID = "app_0b7d1c3e-5a2f-4e6b-8c9d-1a2b3c4d5e6f"
    static let otherID = "0b7d1c3e-5a2f-4e6b-8c9d-1a2b3c4d5e6f"

    static func files(script: String = "n.textContent = 1", name: String = "Water") -> [ExecutorSourceFile] {
        let manifest: JSONValue = [
            "formatVersion": 2, "name": .string(name), "symbol": "drop", "tint": "blue", "version": 1,
            "dataBindings": [], "widgets": [:], "web": ["bridgeVersion": 1],
        ]
        let orbit: JSONValue = ["package": ["formatVersion": 1], "manifest": manifest]
        return [
            .text(path: "index.ts", content: OrbitPackage.defaultIndex),
            .text(path: "package.json", content: #"{"name":"orbit-water","private":true}"#),
            .text(path: "orbit.json", content: String(decoding: try! orbit.encoded(), as: UTF8.self)),
            .text(path: "ui/index.html", content: #"<!DOCTYPE html><html><body><p id="n"></p><script src="/app.js"></script></body></html>"#),
            .text(path: "ui/public/app.js", content: script),
            .text(path: "ui/public/style/main.css", content: "p{color:red}"),
            .text(path: "ui/public/data/sample.json", content: "{}"),
        ]
    }

    static func plain(_ id: String, web: String? = nil) throws -> MiniAppManifest {
        var json: JSONValue = ["formatVersion": 2, "id": .string(id), "name": .string(id), "symbol": "drop", "tint": "blue",
                               "version": 1, "dataBindings": [], "widgets": [:]]
        if let web { json = .object(json.object!.merging(["web": ["bridgeVersion": 1, "html": .string(web)]]) { $1 }) }
        return try MiniAppManifest.decode(json.encoded())
    }

    static func install(_ deployment: String, app: String = executorID) -> OrbitInstall {
        OrbitInstall(organization: "hrudek", executorAppID: app, slug: "orbit-water", deploymentID: deployment, sourceCommit: "c-\(deployment)")
    }
}

private struct Sandbox {
    let root: URL
    let store: OrbitAppStore

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "orbit-apps-\(UUID().uuidString)", directoryHint: .isDirectory)
        store = OrbitAppStore(directory: root.appending(path: "OrbitApps", directoryHint: .isDirectory),
                              manifests: MiniAppStore(directory: root.appending(path: "MiniApps", directoryHint: .isDirectory)))
    }

    func files(_ id: String = Apps.id) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.directory.appending(path: id).path)) ?? []).sorted()
    }

    func packages(_ id: String = Apps.id) -> [String] {
        files(id).map { name in
            guard name.hasSuffix(".pkg"), let dash = name.lastIndex(of: "-") else { return name }
            return String(name[..<dash]) + ".pkg"
        }.sorted()
    }

    func url(_ name: String, _ id: String = Apps.id) -> URL {
        store.directory.appending(path: "\(id)/\(name)")
    }

    func livePackage(_ id: String = Apps.id) throws -> String {
        try #require(files(id).first { $0.hasSuffix(".pkg") })
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

struct OrbitAppStoreTests {
    @Test func installWritesOnePackagePerDeploymentAndTheManifest() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let app = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        #expect(app.orbitID == Apps.id)
        #expect(box.packages() == ["current.json", "dpl_1.pkg"])
        #expect(box.store.current(Apps.id) == app)
        #expect(box.store.manifests.manifest(id: Apps.id) == app.manifest)
        #expect(app.manifest.web?.html.contains("/app.js") == true)
        #expect(Set(app.publicFiles.keys) == ["/app.js", "/style/main.css", "/data/sample.json"])
        #expect(box.store.installedIDs() == [Apps.id])
    }

    @Test func installingTheSameDeploymentAgainIsIdempotent() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let first = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        try box.store.manifests.delete(id: Apps.id)
        let second = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        #expect(first == second)
        #expect(box.store.manifests.manifest(id: Apps.id) == first.manifest)
        #expect(box.packages() == ["current.json", "dpl_1.pkg"])
    }

    @Test func anUpdateReplacesThePreviousPackageOnceLive() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        let staged = try box.store.stage(Apps.files(script: "n.textContent = 2"), as: Apps.install("dpl_2"))
        #expect(staged.packageName.hasPrefix("dpl_2-"))
        #expect(box.packages() == ["current.json", "dpl_1.pkg", "dpl_2.pkg"])
        #expect(box.store.current(Apps.id)?.install.deploymentID == "dpl_1")
        try box.store.activate(staged)
        #expect(box.packages() == ["current.json", "dpl_2.pkg"])
        #expect(box.store.current(Apps.id)?.publicFiles["/app.js"]?.data == Data("n.textContent = 2".utf8))
    }

    @Test func anInterruptedInstallKeepsTheLastWorkingVersionAndARetryFinishesIt() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let live = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        try box.store.stage(Apps.files(script: "n.textContent = 2"), as: Apps.install("dpl_2"))
        try Data("{\"torn".utf8).write(to: box.url("dpl_3-0000000000000000.pkg"))
        #expect(box.store.current(Apps.id) == live)
        #expect(box.store.manifests.manifest(id: Apps.id) == live.manifest)
        let staged = try box.store.stage(Apps.files(script: "n.textContent = 2"), as: Apps.install("dpl_2"))
        try Data("{\"torn".utf8).write(to: box.url(staged.packageName))
        let retried = try box.store.install(Apps.files(script: "n.textContent = 2"), as: Apps.install("dpl_2"))
        #expect(box.store.current(Apps.id) == retried)
        #expect(box.packages() == ["current.json", "dpl_2.pkg"])
    }

    @Test func aBrokenLivePackageReadsAsNotInstalled() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        try Data("{}".utf8).write(to: box.url(box.livePackage()))
        #expect(box.store.current(Apps.id) == nil)
        #expect(try box.store.install(Apps.files(), as: Apps.install("dpl_1")).install.deploymentID == "dpl_1")
        #expect(box.store.current(Apps.id) != nil)
    }

    @Test func anInvalidPackageWritesNothingAndKeepsTheLiveOne() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let live = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        var broken = Apps.files(name: "New")
        broken.append(.text(path: "ui/public/../index.ts", content: "x"))
        #expect(throws: OrbitPackage.Rejection.invalidPath("ui/public/../index.ts")) {
            try box.store.install(broken, as: Apps.install("dpl_2"))
        }
        #expect(throws: OrbitAppStore.Failure.invalidDeploymentID("../dpl_2")) {
            try box.store.install(Apps.files(), as: Apps.install("../dpl_2"))
        }
        #expect(throws: OrbitAppStore.Failure.invalidAppID("app_water")) {
            try box.store.install(Apps.files(), as: Apps.install("dpl_2", app: "app_water"))
        }
        #expect(box.packages() == ["current.json", "dpl_1.pkg"])
        #expect(box.store.current(Apps.id) == live)
        #expect(box.store.manifests.manifest(id: Apps.id)?.name == "Water")
    }

    @Test func theSameDeploymentWithOtherContentDoesNotOverwriteTheLivePackage() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let live = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        let liveName = try box.livePackage()
        let liveBytes = try Data(contentsOf: box.url(liveName))
        let staged = try box.store.stage(Apps.files(script: "changed()"), as: Apps.install("dpl_1"))
        #expect(staged.packageName != liveName)
        #expect(try Data(contentsOf: box.url(liveName)) == liveBytes)
        #expect(box.store.current(Apps.id) == live)
        try box.store.activate(staged)
        #expect(box.store.current(Apps.id) == staged.app)
        #expect(box.files() == ["current.json", staged.packageName])
    }

    @Test func aFailedManifestWriteIsRepairedByReconcile() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        let manifests = box.store.manifests.directory
        try FileManager.default.removeItem(at: manifests)
        try Data().write(to: manifests)
        #expect(throws: (any Error).self) { try box.store.install(Apps.files(name: "New"), as: Apps.install("dpl_2")) }
        #expect(box.store.current(Apps.id)?.manifest.name == "New")
        try FileManager.default.removeItem(at: manifests)
        box.store.reconcile()
        #expect(box.store.manifests.manifest(id: Apps.id)?.name == "New")
    }

    @Test func aCrashBetweenRecordAndManifestHealsOnReconcile() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        try box.store.manifests.save(Apps.plain("agenda"))
        let staged = try box.store.stage(Apps.files(name: "New"), as: Apps.install("dpl_2"))
        try box.store.writeRecord(staged)
        #expect(box.store.current(Apps.id) == staged.app)
        #expect(box.store.manifests.manifest(id: Apps.id)?.name == "Water")
        box.store.reconcile()
        #expect(box.store.manifests.manifest(id: Apps.id) == staged.app.manifest)
        #expect(box.files() == ["current.json", staged.packageName])
        #expect(box.store.manifests.manifest(id: "agenda") != nil)
    }

    @Test func racingInstallsLeaveOneConsistentLiveVersion() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let store = box.store
        DispatchQueue.concurrentPerform(iterations: 8) { index in
            _ = try? store.install(Apps.files(script: "n.textContent = \(index)"), as: Apps.install("dpl_\(index)"))
        }
        let live = try #require(box.store.current(Apps.id))
        let livePackage = try box.livePackage()
        #expect(box.files() == ["current.json", livePackage])
        #expect(box.files().filter { $0.hasSuffix(".pkg") }.count == 1)
        #expect(box.store.manifests.manifest(id: Apps.id) == live.manifest)
        let later = try box.store.install(Apps.files(script: "last()"), as: Apps.install("dpl_last"))
        #expect(box.store.current(Apps.id) == later)
    }

    @Test func removeDeletesThePackagesAndManifest() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        try box.store.install(Apps.files(name: "Two"), as: Apps.install("dpl_9", app: Apps.otherExecutorID))
        try box.store.manifests.save(Apps.plain("agenda"))
        try box.store.remove(Apps.id)
        #expect(box.store.current(Apps.id) == nil)
        #expect(box.store.manifests.manifest(id: Apps.id) == nil)
        #expect(box.store.installedIDs() == [Apps.otherID])
        try box.store.remove(Apps.id)
    }
}

struct WebAppResourcesTests {
    private static func resources() throws -> (WebAppResources, Sandbox) {
        let box = try Sandbox()
        let app = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        return (WebAppResources.resolve(app.manifest, store: box.store), box)
    }

    private static func get(_ resources: WebAppResources, _ url: String, method: String = "GET") -> Int {
        resources.respond(method: method, url: URL(string: url)).status
    }

    @Test func servesOnlyThePublicMapWithItsType() throws {
        let (resources, box) = try Self.resources()
        defer { box.remove() }
        let base = "orbit-app://\(Apps.id)"
        let script = resources.respond(method: "GET", url: URL(string: "\(base)/app.js"))
        #expect(script.status == 200)
        #expect(script.body == Data("n.textContent = 1".utf8))
        #expect(script.headers["Content-Type"] == "text/javascript; charset=utf-8")
        #expect(resources.respond(method: "GET", url: URL(string: "\(base)/style/main.css")).headers["Content-Type"] == "text/css; charset=utf-8")
        #expect(Self.get(resources, "\(base)/app.js?v=2") == 200)
        #expect(Self.get(resources, "\(base)/%61pp.js") == 200)
        #expect(Self.get(resources, "\(base)/app.js", method: "POST") == 404)
        #expect(Self.get(resources, "\(base)/app.js", method: "HEAD") == 404)
        #expect(resources.respond(method: nil, url: URL(string: "\(base)/app.js")).status == 404)
    }

    @Test(arguments: ["index.ts", "orbit.json", "package.json", "ui/index.html", "index.html", "ui/public/app.js", "", "style",
                      "style/", "App.js", "app.js/", "./app.js", "%2E%2E/index.ts", "style%2Fmain.css", "style%5Cmain.css", "..%2Findex.ts"])
    func neverServesAnythingElse(_ path: String) throws {
        let (resources, box) = try Self.resources()
        defer { box.remove() }
        #expect(Self.get(resources, "orbit-app://\(Apps.id)/\(path)") == 404)
    }

    @Test func traversalDoesNotEscapeThePublicMap() throws {
        let (resources, box) = try Self.resources()
        defer { box.remove() }
        let base = "orbit-app://\(Apps.id)"
        for path in ["/../index.ts", "/../../orbit.json", "/style/../../package.json", "/../ui/index.html", "/..%2F..%2Forbit.json"] {
            #expect(Self.get(resources, base + path) == 404, "\(path)")
        }
    }

    @Test func requiresTheExactOrigin() throws {
        let (resources, box) = try Self.resources()
        defer { box.remove() }
        for url in ["orbit-app://\(Apps.otherID)/app.js", "orbit-app://\(Apps.id.uppercased())/app.js", "orbit-app://\(Apps.id).evil/app.js",
                    "orbit-app://\(Apps.id):80/app.js", "orbit-app://user@\(Apps.id)/app.js", "https://\(Apps.id)/app.js",
                    "file:///app.js", "orbit-app:///app.js", "orbit-app:app.js"] {
            #expect(Self.get(resources, url) == 404, "\(url)")
        }
        #expect(resources.respond(method: "GET", url: nil).status == 404)
    }

    @Test func anotherAppsFilesAreNotServedOnThisOrigin() throws {
        let (resources, box) = try Self.resources()
        defer { box.remove() }
        let other = try box.store.install(Apps.files(script: "other()"), as: Apps.install("dpl_9", app: Apps.otherExecutorID))
        let otherResources = WebAppResources.resolve(other.manifest, store: box.store)
        #expect(otherResources.host == Apps.otherID)
        #expect(otherResources.respond(method: "GET", url: URL(string: "orbit-app://\(Apps.id)/app.js")).status == 404)
        #expect(resources.respond(method: "GET", url: URL(string: "orbit-app://\(Apps.otherID)/app.js")).status == 404)
        #expect(otherResources.respond(method: "GET", url: URL(string: "orbit-app://\(Apps.otherID)/app.js")).body == Data("other()".utf8))
    }

    @Test func anOpenViewStaysOnItsDeploymentUntilItReloads() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let first = try box.store.install(Apps.files(), as: Apps.install("dpl_1"))
        let open = WebAppResources.resolve(first.manifest, store: box.store)
        let second = try box.store.install(Apps.files(script: "n.textContent = 2"), as: Apps.install("dpl_2"))
        #expect(box.packages() == ["current.json", "dpl_2.pkg"])
        #expect(open.respond(method: "GET", url: URL(string: "orbit-app://\(Apps.id)/app.js")).body == Data("n.textContent = 1".utf8))
        let reloaded = WebAppResources.resolve(second.manifest, store: box.store)
        #expect(reloaded.respond(method: "GET", url: URL(string: "orbit-app://\(Apps.id)/app.js")).body == Data("n.textContent = 2".utf8))
    }

    @Test func anAppWithoutAPackageServesNothing() throws {
        let app = try Apps.plain("agenda", web: "<p>hi</p>")
        let store = OrbitAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "none-\(UUID().uuidString)"),
                                  manifests: MiniAppStore(directory: FileManager.default.temporaryDirectory.appending(path: "none-m-\(UUID().uuidString)")))
        let resources = WebAppResources.resolve(app, store: store)
        #expect(resources.web == app.web)
        #expect(resources.respond(method: "GET", url: URL(string: "orbit-app://agenda/")).status == 404)
    }

    @Test func aNavigationGetsThePageUnlessTheAddressHasAFile() throws {
        func file(_ text: String, _ type: String) -> OrbitPackage.PublicFile {
            OrbitPackage.PublicFile(data: Data(text.utf8), mimeType: type)
        }
        let resources = WebAppResources(host: "agenda", web: MiniAppWeb(html: "<html><body>start</body></html>"),
                                        files: ["/help.html": file("<html><body>help</body></html>", "text/html; charset=utf-8"),
                                                "/notes.txt": file("notes", "text/plain; charset=utf-8")])
        func page(_ path: String) -> String {
            String(decoding: resources.respond(method: "GET", url: URL(string: "orbit-app://agenda\(path)"), document: true).body, as: UTF8.self)
        }
        for path in ["/", "/?item=3", "/items/3"] { #expect(page(path).contains("start"), "\(path)") }
        #expect(page("/help.html").contains("help"))
        #expect(page("/help.html").contains("Content-Security-Policy") && page("/").contains("Content-Security-Policy"))
        #expect(page("/notes.txt") == "notes")
        #expect(resources.respond(method: "GET", url: URL(string: "orbit-app://other/"), document: true).status == 404)
        #expect(resources.respond(method: "POST", url: URL(string: "orbit-app://agenda/"), document: true).status == 404)
    }
}
