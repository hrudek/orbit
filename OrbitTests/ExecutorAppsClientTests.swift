import Foundation
import Testing

struct ExecutorAppsClientTests {
    static let appID = "app_fec556c2-2b1d-4a8e-9a43-3f0c2d7e5b11"
    static let app: JSONValue = [
        "id": .string(appID), "slug": "orbit-wasser", "code": "code_1", "repository": "code_1", "owner": "usr_1",
        "name": "Orbit · Wasser", "activeVersion": "dpl_2", "activeDeployment": "dpl_2", "copiedFrom": .null,
        "requirements": ["accounts": [:]], "createdAt": "2026-12-15T10:00:00Z",
    ]
    static let commit = String(repeating: "a", count: 40)

    @Test func readsTheOrganizationFromContextOnce() async throws {
        let executor = FakeExecutor([
            .value(["organization": "6a61000f", "slug": "hrudek", "role": "owner", "gitOrigins": ["https://git.executor.sh"]]),
            .value([Self.app]),
            .value(["version": "0.0.1-beta.153"]),
        ])
        let client = ExecutorAppsClient(client: executor)
        #expect(try await client.list() == [ExecutorApp(id: Self.appID, slug: "orbit-wasser", name: "Orbit · Wasser", activeVersion: "dpl_2")])
        #expect(try await client.frameworkRelease() == "0.0.1-beta.153")
        #expect(executor.calls.map(\.path) == [ExecutorAppsClient.Tool.context, ExecutorAppsClient.Tool.list,
                                              ExecutorAppsClient.Tool.frameworkRelease])
        #expect(executor.calls[1].input == ["path": ["organization": "hrudek"]])
    }

    @Test func createsWithFilesInBody() async throws {
        let executor = FakeExecutor([.value(Self.app)])
        let client = ExecutorAppsClient(client: executor, organization: "hrudek")
        let files: [ExecutorSourceFile] = [.text(path: "index.ts", content: "x"), .text(path: "ui/public/a.txt", content: "hi")]
        let app = try await client.create(name: "Orbit · Wasser", files: files)
        #expect(app.id == Self.appID)
        #expect(executor.calls.first?.path == ExecutorAppsClient.Tool.create)
        #expect(executor.calls.first?.input == ["path": ["organization": "hrudek"], "body": [
            "name": "Orbit · Wasser",
            "files": [["path": "index.ts", "content": "x"], ["path": "ui/public/a.txt", "content": "hi"]],
        ]])
    }

    @Test func readsWorkingAndDeployedSource() async throws {
        let executor = FakeExecutor([
            .value(["revision": ["code": "code_1", "commit": .string(Self.commit)], "canEdit": true, "namespace": .null,
                    "gitPath": "x", "gitUrl": "https://git", "publication": .null,
                    "files": [["path": "index.ts", "content": "x"], ["path": "ui/public/a.js", "content": "1"]]]),
            .value(["id": "dpl_1", "code": "code_1", "owner": "usr_1", "sourceCommit": .string(Self.commit), "build": "bld_1",
                    "createdAt": "2026-12-15T10:00:00Z", "files": [["path": "orbit.json", "content": "{}"]]]),
        ])
        let client = ExecutorAppsClient(client: executor, organization: "hrudek")
        let working = try await client.workingSource(app: Self.appID)
        #expect(working == ExecutorWorkingSource(commit: Self.commit, files: [
            .text(path: "index.ts", content: "x"), .text(path: "ui/public/a.js", content: "1"),
        ], canEdit: true))
        let deployed = try await client.deployedSource(app: Self.appID, version: "dpl_1")
        #expect(deployed == ExecutorDeployedSource(id: "dpl_1", sourceCommit: Self.commit,
                                                   files: [.text(path: "orbit.json", content: "{}")]))
        #expect(executor.calls.map(\.input) == [
            ["path": ["organization": "hrudek", "app": .string(Self.appID)]],
            ["path": ["organization": "hrudek", "app": .string(Self.appID)], "query": ["version": "dpl_1"]],
        ])
    }

    @Test func commitsDeploysAndActivates() async throws {
        let version: JSONValue = ["id": "dpl_3", "code": "code_1", "owner": "usr_1", "sourceCommit": .string(Self.commit),
                                  "build": "bld_3", "createdAt": "2026-12-15T11:00:00Z"]
        let executor = FakeExecutor([
            .value(["revision": ["code": "code_1", "commit": .string(Self.commit)], "removed": ["count": 1, "paths": ["old.js"]]]),
            .value(["app": Self.app, "version": version, "deployment": version]),
            .value(["app": Self.app, "deployment": version]),
            .value([["id": "dpl_3", "code": "code_1", "owner": "usr_1", "createdAt": "2026-12-15T11:00:00Z", "fileCount": 4]]),
            .value(Self.app),
            .value(["app": .string(Self.appID)]),
        ])
        let client = ExecutorAppsClient(client: executor, organization: "hrudek")
        let files: [ExecutorSourceFile] = [.text(path: "index.ts", content: "x")]
        #expect(try await client.commit(app: Self.appID, expected: "c0", files: files, message: "Edit")
                == ExecutorCommitResult(commit: Self.commit, removedCount: 1, removedPaths: ["old.js"]))
        let deployed = try await client.deploy(app: Self.appID, commit: Self.commit)
        #expect(deployed.version == "dpl_3")
        #expect(deployed.sourceCommit == Self.commit)
        #expect(try await client.deploy(app: Self.appID, files: files).version == "dpl_3")
        #expect(try await client.versions(app: Self.appID) == [ExecutorAppVersion(id: "dpl_3", createdAt: "2026-12-15T11:00:00Z", fileCount: 4)])
        #expect(try await client.activate(app: Self.appID, version: "dpl_1", expectedVersion: "dpl_3").activeVersion == "dpl_2")
        try await client.remove(app: Self.appID)

        let path: JSONValue = ["organization": "hrudek", "app": .string(Self.appID)]
        #expect(executor.calls.map(\.path) == [
            ExecutorAppsClient.Tool.commit, ExecutorAppsClient.Tool.deploy, ExecutorAppsClient.Tool.deploy,
            ExecutorAppsClient.Tool.versions, ExecutorAppsClient.Tool.activate, ExecutorAppsClient.Tool.remove,
        ])
        #expect(executor.calls[0].input == ["path": path, "body": [
            "expected": "c0", "files": [["path": "index.ts", "content": "x"]], "message": "Edit",
        ]])
        #expect(executor.calls[1].input == ["path": path, "body": ["commit": .string(Self.commit)]])
        #expect(executor.calls[2].input == ["path": path, "body": ["files": [["path": "index.ts", "content": "x"]]]])
        #expect(executor.calls[4].input == ["path": path, "body": ["version": "dpl_1", "expectedVersion": "dpl_3"]])
        #expect(executor.calls[5].input == ["path": path])
    }

    @Test func passesStructuredFailuresAndPausesThrough() async throws {
        let executor = FakeExecutor([.approvalRequired(ExecutorApproval(requestID: "req-1", message: "App löschen?"))])
        executor.failures[ExecutorAppsClient.Tool.commit] = .failed(ExecutorFailure(
            status: 409, code: "SourceError", message: "The app's source changed since it was read."))
        let client = ExecutorAppsClient(client: executor, organization: "hrudek")
        do {
            try await client.remove(app: Self.appID)
            Issue.record("expected a pause")
        } catch ExecutorError.failed(let failure) {
            #expect(failure.kind == .approvalRequired)
            #expect(failure.approval?.requestID == "req-1")
        }
        do {
            _ = try await client.commit(app: Self.appID, expected: "c0", files: [], message: "m")
            Issue.record("expected a conflict")
        } catch ExecutorError.failed(let failure) {
            #expect(failure.kind == .sourceConflict)
        }
    }

    @Test func refusesBase64ObjectAndUnknownEncodingEntries() throws {
        #expect(throws: ExecutorError.unsupportedSourceEntry("ui/public/logo.png")) {
            try ExecutorSourceFile(json: ["path": "ui/public/logo.png", "object": .string(String(repeating: "b", count: 40)), "size": 3])
        }
        #expect(throws: ExecutorError.unsupportedSourceEntry("ui/public/a.txt")) {
            try ExecutorSourceFile(json: ["path": "ui/public/a.txt", "content": "aGk=", "encoding": "base64"])
        }
        #expect(throws: ExecutorError.unsupportedSourceEntry("ui/public/a.txt")) {
            try ExecutorSourceFile(json: ["path": "ui/public/a.txt", "content": "hi", "encoding": "utf-8"])
        }
        #expect(try ExecutorSourceFile(json: ["path": "a.txt", "content": "hi"]) == .text(path: "a.txt", content: "hi"))
    }

    @Test func rejectsUnreadableResults() async {
        let executor = FakeExecutor([.value(["files": []]), .value(["version": ["id": "dpl_1"]])])
        let client = ExecutorAppsClient(client: executor, organization: "hrudek")
        await #expect(throws: ExecutorError.self) { try await client.workingSource(app: Self.appID) }
        await #expect(throws: ExecutorError.self) { try await client.deploy(app: Self.appID, commit: Self.commit) }
    }
}
