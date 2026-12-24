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
