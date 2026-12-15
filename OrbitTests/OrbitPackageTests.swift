import Foundation
import Testing

/// Swift-side package fixtures; docs/fixtures/packages (U1) will hold the shared set.
private enum Packages {
    static let id = "fec556c2-2b1d-4a8e-9a43-3f0c2d7e5b11"
    static let build = "3f0c9a52-7d1e-4b8a-9c2f-1e5d6a7b8c9d"
    static let html = "<!DOCTYPE html><html><body><p id=\"n\"></p><script src=\"/app.js\"></script></body></html>"

    static func orbitJSON(_ manifest: JSONValue, package: JSONValue = ["formatVersion": 1, "build": .string(build)]) -> ExecutorSourceFile {
        let json: JSONValue = ["package": package, "manifest": manifest]
        return .text(path: "orbit.json", content: String(decoding: try! json.encoded(), as: UTF8.self))
    }

    static let webManifest: JSONValue = [
        "formatVersion": 2, "name": "Wasser", "symbol": "drop", "tint": "blue", "version": 1,
        "dataBindings": [], "widgets": [:], "web": ["bridgeVersion": 1],
    ]

    static func web(extra: [ExecutorSourceFile] = []) -> [ExecutorSourceFile] {
        [
            .text(path: "index.ts", content: OrbitPackage.defaultIndex),
            .text(path: "package.json", content: "{}"),
            orbitJSON(webManifest),
            .text(path: "ui/index.html", content: html),
            .text(path: "ui/public/app.js", content: "document.getElementById('n').textContent = 1"),
            .text(path: "ui/public/style/main.css", content: "p{color:red}"),
        ] + extra
    }

    static func manifest(_ name: String) throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/\(name)")))
    }
}

struct OrbitPackageIdentityTests {
    @Test func orbitIDIsTheExecutorUUID() {
        #expect(OrbitPackage.orbitID(executorAppID: "app_FEC556C2-2b1d-4a8e-9a43-3f0c2d7e5b11") == Packages.id)
        #expect(MiniAppValidator.isValidID(Packages.id))
        #expect(OrbitPackage.orbitID(executorAppID: "app_wasser") == nil)
        #expect(OrbitPackage.orbitID(executorAppID: Packages.id) == nil)
        #expect(OrbitPackage.isOrbitSlug("orbit-wasser"))
        #expect(!OrbitPackage.isOrbitSlug("orbit"))
    }
}

struct OrbitPackagePathTests {
    @Test func acceptsPlainRelativePaths() throws {
        try OrbitPackage.validatePaths(["index.ts", "ui/index.html", "ui/public/vendor/0a1b.min.js", "ui/public/_x-1.json"])
        #expect(OrbitPackage.servedPath("ui/public/vendor/a.js") == "/vendor/a.js")
        #expect(OrbitPackage.servedPath("index.ts") == nil)
        #expect(OrbitPackage.servedPath("ui/index.html") == nil)
    }

    @Test(arguments: ["", "/ui/public/a.js", "ui//a.js", "ui/./a.js", "ui/public/../x", "..", "ui/public/", "ui\\public\\a.js",
                      "ui/public/a%2Fb.js", "ui/public/Ä.json", "ui/public/e\u{301}.js", "ui/public/a\u{7}.js", "ui/public/a b.js"])
    func rejectsInvalidPaths(_ path: String) {
        #expect(throws: OrbitPackage.Rejection.invalidPath(path)) { try OrbitPackage.validatePaths(["index.ts", path]) }
    }

    @Test func rejectsDuplicatesIgnoringCase() {
        #expect(throws: OrbitPackage.Rejection.duplicatePath("ui/public/App.js")) {
            try OrbitPackage.validatePaths(["ui/public/app.js", "ui/public/App.js"])
        }
    }
}

struct OrbitPackageAssemblyTests {
    @Test func assemblesAWebApp() throws {
        let assembled = try OrbitPackage.assemble(Packages.web(), id: Packages.id)
        #expect(assembled.manifest.id == Packages.id)
        #expect(assembled.manifest.web?.html == Packages.html)
        #expect(assembled.manifest.name == "Wasser")
        #expect(assembled.metadata == OrbitPackage.Metadata(build: Packages.build))
        #expect(assembled.publicFiles == [
            "/app.js": .init(data: Data("document.getElementById('n').textContent = 1".utf8), mimeType: "text/javascript; charset=utf-8"),
            "/style/main.css": .init(data: Data("p{color:red}".utf8), mimeType: "text/css; charset=utf-8"),
        ])
    }

    @Test func mimeTypes() {
        #expect(OrbitPackage.mimeType(for: "ui/public/data.JSON") == "application/json; charset=utf-8")
        #expect(OrbitPackage.mimeType(for: "ui/public/icon.svg") == "image/svg+xml; charset=utf-8")
        #expect(OrbitPackage.mimeType(for: "ui/public/lib.mjs") == "text/javascript; charset=utf-8")
        #expect(OrbitPackage.mimeType(for: "ui/public/LICENSE") == "text/plain; charset=utf-8")
    }

    @Test(arguments: ["v1-layout.json", "v2-web-full.json", "v2-widget-only.json", "v2-web-minimal.json"])
    func splitThenAssembleRoundTrips(_ fixture: String) throws {
        let manifest = try Packages.manifest(fixture)
        let metadata = OrbitPackage.Metadata(build: Packages.build, publishID: "8d2b6f0e-1c3a-4e5b-9f7d-2a4c6e8b0d1f")
        let files = try OrbitPackage.split(manifest, metadata: metadata, packageName: "orbit-fixture", frameworkVersion: "0.0.1-beta.153")
        #expect(files.map(\.path).contains("ui/index.html") == (manifest.web != nil))
        let assembled = try OrbitPackage.assemble(files, id: manifest.id)
        #expect(assembled.manifest == manifest)
        #expect(assembled.metadata == metadata)
        #expect(assembled.publicFiles.isEmpty)
    }

    @Test func splitWritesTheExecutorAppAroundTheManifest() throws {
        let manifest = try OrbitPackage.assemble(Packages.web(), id: Packages.id).manifest
        let files = try OrbitPackage.split(manifest, packageName: "orbit-wasser", frameworkVersion: "0.0.1-beta.153",
                                           extraFiles: [.text(path: "ui/public/app.js", content: "1")])
        #expect(files.map(\.path) == ["index.ts", "package.json", "orbit.json", "ui/index.html", "ui/public/app.js"])
        #expect(files[0] == .text(path: "index.ts", content: OrbitPackage.defaultIndex))
        let (packageJSON, orbitJSON, html) = (files[1].content, files[2].content, files[3].content)
        #expect(try JSONValue.decode(Data(packageJSON.utf8)) == [
            "name": "orbit-wasser", "private": true, "type": "module", "dependencies": ["apps": "0.0.1-beta.153"],
        ])
        let orbit = try JSONValue.decode(Data(orbitJSON.utf8))
        #expect(orbit["package"] == ["formatVersion": 1])
        #expect(orbit["manifest"]?["id"] == nil)
        #expect(orbit["manifest"]?["web"]?["html"] == nil)
        #expect(html == Packages.html)

        // Server tools: the app's own index.ts and package.json are kept.
        let tools = try OrbitPackage.split(manifest, packageName: "orbit-wasser", frameworkVersion: "1",
                                           extraFiles: [.text(path: "index.ts", content: "tools"), .text(path: "package.json", content: "{}")])
        #expect(tools.first { $0.path == "index.ts" } == .text(path: "index.ts", content: "tools"))
        #expect(tools.first { $0.path == "package.json" } == .text(path: "package.json", content: "{}"))
    }

    @Test func splitRejectsWhatAssemblyRejects() throws {
        let manifest = try OrbitPackage.assemble(Packages.web(), id: Packages.id).manifest
        func split(_ extra: [ExecutorSourceFile]) -> OrbitPackage.Rejection? {
            do {
                _ = try OrbitPackage.split(manifest, packageName: "orbit-wasser", frameworkVersion: "1", extraFiles: extra)
                return nil
            } catch {
                return error as? OrbitPackage.Rejection
            }
        }
        #expect(split([.text(path: "orbit.json", content: "stale")]) == .duplicatePath("orbit.json"))
        #expect(split([.text(path: "UI/index.html", content: "stale")]) == .duplicatePath("UI/index.html"))
        #expect(split([.text(path: "ui/public/a.js", content: ""), .text(path: "ui/public/A.js", content: "")])
                == .duplicatePath("ui/public/A.js"))
        #expect(split([.text(path: "ui/public/a.bin", content: "\u{0}")]) == .binaryEntry("ui/public/a.bin"))
        #expect(split([.text(path: "ui/public/big.js", content: String(repeating: "x", count: OrbitPackage.maxPublicBytes + 1))])
                == .publicFilesTooLarge(OrbitPackage.maxPublicBytes + 1))
        #expect(split((0..<197).map { .text(path: "ui/public/f\($0).js", content: "") }) == .tooManyFiles(201))
        #expect(split([.text(path: "ui/public/../x", content: "")]) == .invalidPath("ui/public/../x"))
    }

    // MARK: Rejections

    private func rejection(_ files: [ExecutorSourceFile]) -> OrbitPackage.Rejection? {
        do {
            _ = try OrbitPackage.assemble(files, id: Packages.id)
            return nil
        } catch {
            return error as? OrbitPackage.Rejection
        }
    }

    private func replacing(_ path: String, with file: ExecutorSourceFile?) -> [ExecutorSourceFile] {
        Packages.web().compactMap { $0.path == path ? file : $0 }
    }

    private func withManifest(_ change: (inout [String: JSONValue]) -> Void) -> [ExecutorSourceFile] {
        var manifest = Packages.webManifest.object!
        change(&manifest)
        return replacing("orbit.json", with: Packages.orbitJSON(.object(manifest)))
    }

    @Test func rejectsMissingOrUnreadableOrbitJSON() {
        #expect(rejection(replacing("orbit.json", with: nil)) == .missingOrbitJSON)
        #expect(rejection(replacing("orbit.json", with: .text(path: "orbit.json", content: "{"))) == .unreadableOrbitJSON("not JSON"))
        #expect(rejection(replacing("orbit.json", with: Packages.orbitJSON(Packages.webManifest, package: [:])))
                == .unreadableOrbitJSON("no package.formatVersion"))
        #expect(rejection(replacing("orbit.json", with: Packages.orbitJSON(Packages.webManifest, package: ["formatVersion": 2])))
                == .unsupportedFormatVersion(2))
        #expect(rejection(replacing("orbit.json", with: Packages.orbitJSON(Packages.webManifest, package: ["formatVersion": 1, "author": "claude"])))
                == .unknownField("package.author"))
        #expect(rejection(replacing("orbit.json", with: Packages.orbitJSON(Packages.webManifest, package: ["formatVersion": 1, "build": "3f0c9a52"])))
                == .notAUUID("package.build"))
        let extra: JSONValue = ["package": ["formatVersion": 1], "manifest": Packages.webManifest, "notes": "x"]
        let withExtra = ExecutorSourceFile.text(path: "orbit.json", content: String(decoding: try! extra.encoded(), as: UTF8.self))
        #expect(rejection(replacing("orbit.json", with: withExtra)) == .unknownField("notes"))
    }

    @Test func rejectsIDOrHTMLInsideTheManifest() {
        #expect(rejection(withManifest { $0["id"] = "wasser" }) == .manifestHasID)
        #expect(rejection(withManifest { $0["web"] = ["bridgeVersion": 1, "html": "<html></html>"] }) == .manifestHasHTML)
    }

    @Test func rejectsHTMLWithoutWebAndTheReverse() {
        #expect(rejection(replacing("ui/index.html", with: nil)) == .webWithoutHTML)
        #expect(rejection(withManifest {
            $0["web"] = nil
            $0["formatVersion"] = 1
            $0["layout"] = ["type": "text", "text": "Hi"]
        }) == .htmlWithoutWeb)
    }

    @Test func rejectsBinaryText() {
        let nul = ExecutorSourceFile.text(path: "ui/public/data.bin", content: "a\u{0}b")
        #expect(rejection(Packages.web(extra: [nul])) == .binaryEntry("ui/public/data.bin"))
    }

    @Test func rejectsTooManyFilesOrTooManyPublicBytes() {
        let many = (0..<195).map { ExecutorSourceFile.text(path: "ui/public/f\($0).js", content: "") }
        #expect(rejection(Packages.web(extra: many)) == .tooManyFiles(201))
        let big = ExecutorSourceFile.text(path: "ui/public/big.js", content: String(repeating: "x", count: OrbitPackage.maxPublicBytes))
        let otherBytes = "document.getElementById('n').textContent = 1".utf8.count + "p{color:red}".utf8.count
        #expect(rejection(Packages.web(extra: [big])) == .publicFilesTooLarge(OrbitPackage.maxPublicBytes + otherBytes))
    }

    @Test func rejectsInvalidPathsAndOversizedPages() {
        #expect(rejection(Packages.web(extra: [.text(path: "ui/public/../x.js", content: "")])) == .invalidPath("ui/public/../x.js"))
        #expect(rejection(Packages.web(extra: [.text(path: "UI/public/App.js", content: "")])) == .duplicatePath("UI/public/App.js"))
        let page = "<html><body>" + String(repeating: "x", count: MiniAppWeb.maxHTMLBytes) + "</body></html>"
        #expect(rejection(replacing("ui/index.html", with: .text(path: "ui/index.html", content: page)))
                == .htmlTooLarge(page.utf8.count))
    }

    @Test func rejectsManifestsTheValidatorRejects() {
        #expect(rejection(withManifest { $0["name"] = " " }) == .invalidManifest("name: must not be empty"))
        guard case .invalidManifest? = rejection(withManifest { $0["symbol"] = nil }) else {
            Issue.record("a manifest without symbol must not decode")
            return
        }
    }
}

struct OrbitPackageVendoringTests {
    private let chart = URL(string: "https://cdn.jsdelivr.net/npm/chart.js@4.4.1/dist/chart.umd.min.js")!

    private func served(_ plan: OrbitPackage.VendoringPlan, _ index: Int) -> String {
        OrbitPackage.servedPath(plan.downloads[index].path)!
    }

    @Test func rewritesQuotedScriptsAndStylesheets() throws {
        let html = """
        <html><head>
        <script src="https://cdn.jsdelivr.net/npm/chart.js@4.4.1/dist/chart.umd.min.js" integrity="sha384-x"></script>
        <link href='https://fonts.example.com/a.css?family=A&amp;display=swap' rel="preload stylesheet">
        <link rel="icon" href="https://e.test/icon.png">
        <script src="/app.js"></script><script src="http://insecure.test/a.js"></script>
        </head><body></body></html>
        """
        let plan = OrbitPackage.planVendoring(html: html)
        let font = try #require(URL(string: "https://fonts.example.com/a.css?family=A&display=swap"))
        #expect(plan.downloads.map(\.url) == [chart, font])
        #expect(plan.downloads[0].path.hasPrefix("ui/public/vendor/") && plan.downloads[0].path.hasSuffix(".js"))
        #expect(plan.downloads[1].path.hasPrefix("ui/public/vendor/") && plan.downloads[1].path.hasSuffix(".css"))
        try OrbitPackage.validatePaths(plan.downloads.map(\.path))
        #expect(plan.html == """
        <html><head>
        <script src="\(served(plan, 0))" integrity="sha384-x"></script>
        <link href='\(served(plan, 1))' rel="preload stylesheet">
        <link rel="icon" href="https://e.test/icon.png">
        <script src="/app.js"></script><script src="http://insecure.test/a.js"></script>
        </head><body></body></html>
        """)
        #expect(OrbitPackage.planVendoring(html: plan.html).downloads.isEmpty)
    }

    @Test func skipsCommentsScriptBodiesAndUnquotedURLs() {
        let html = """
        <!-- <script src="https://e.test/old.js"></script> -->
        <script>const tag = '<script src="https://e.test/in-js.js"><\\/script>'; const link = "<link rel='stylesheet' href='https://e.test/x.css'>"</script>
        <SCRIPT SRC=https://e.test/unquoted.js></SCRIPT>
        <body></body>
        """
        let plan = OrbitPackage.planVendoring(html: html)
        #expect(plan == OrbitPackage.VendoringPlan(html: html, downloads: []))
    }

    @Test func aScriptEndsOnlyAtItsClosingTag() {
        let html = #"<script>const a = "</scripture> <script src='https://e.test/in.js'>"</script >"#
            + #"<script src="https://cdn.jsdelivr.net/npm/chart.js@4.4.1/dist/chart.umd.min.js"></script>"#
        let plan = OrbitPackage.planVendoring(html: html)
        #expect(plan.downloads.map(\.url) == [chart])
        #expect(plan.html.contains("https://e.test/in.js"))
    }

    @Test(arguments: ["textarea", "title", "style", "noscript"])
    func rawTextBodiesStayAsTheyAre(_ element: String) {
        let html = #"<\#(element)><script src="https://e.test/a.js"></script><link rel="stylesheet" href="https://e.test/a.css"></\#(element)>"#
        #expect(OrbitPackage.planVendoring(html: html) == OrbitPackage.VendoringPlan(html: html, downloads: []))
    }

    @Test func aQuotedGreaterThanStaysInsideTheTag() {
        let html = #"<script data-note="a > b" src="https://cdn.jsdelivr.net/npm/chart.js@4.4.1/dist/chart.umd.min.js"></script>"#
        let plan = OrbitPackage.planVendoring(html: html)
        #expect(plan.downloads.map(\.url) == [chart])
        #expect(plan.html == #"<script data-note="a > b" src="\#(served(plan, 0))"></script>"#)
    }

    @Test func oneFilePerURLAndKind() {
        let url = chart.absoluteString
        let html = "<script src='\(url)'></script><script src=\"\(url)\"></script><link rel=stylesheet href=\"\(url)\">"
        let plan = OrbitPackage.planVendoring(html: html)
        #expect(plan.downloads.map(\.url) == [chart, chart])
        #expect(plan.downloads[0].path.hasSuffix(".js"))
        #expect(plan.downloads[1].path.hasSuffix(".css"))
        #expect(plan.html == "<script src='\(served(plan, 0))'></script><script src=\"\(served(plan, 0))\"></script>"
                + "<link rel=stylesheet href=\"\(served(plan, 1))\">")
    }

    @Test func aPageWithoutExternalFilesStaysTheSame() {
        let plan = OrbitPackage.planVendoring(html: Packages.html)
        #expect(plan == OrbitPackage.VendoringPlan(html: Packages.html, downloads: []))
    }
}
