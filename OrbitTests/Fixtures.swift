import Foundation

final class BundleMarker {}

enum Fixtures {
    static let german = Locale(identifier: "de_DE")
    static let berlin = TimeZone(identifier: "Europe/Berlin")!

    static func docURL(_ name: String) -> URL {
        #if canImport(Darwin)
        let file = URL(filePath: name)
        return Bundle(for: BundleMarker.self).url(forResource: file.deletingPathExtension().lastPathComponent,
                                                  withExtension: file.pathExtension)!
        #else
        URL(filePath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "docs/\(name)")
        #endif
    }

    static func stepsManifest() throws -> MiniAppManifest {
        try MiniAppManifest.decode(Data(contentsOf: docURL("examples/steps.miniapp.json")))
    }

    static func date(_ text: String) -> Date {
        try! Date(text, strategy: .iso8601)
    }

    static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "orbit-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }
}

final class FakeBrowser: ExecutorBrowsing, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var searches: [JSONValue] = []
    var result: JSONValue = ["items": [["path": "tools.gmail.readMessage", "input": "{ messageId: string }"]]]
    var error: ExecutorError?
    var beforeSearch: (@Sendable () async -> Void)?

    func search(_ input: JSONValue) async throws -> JSONValue {
        await beforeSearch?()
        return try lock.withLock {
            searches.append(input)
            if let error { throw error }
            return result
        }
    }

    func describe(_ paths: [String]) async throws -> JSONValue {
        ["items": .array(paths.map { ["path": .string($0), "signature": "(input: { messageId: string }) => unknown"] })]
    }
}
