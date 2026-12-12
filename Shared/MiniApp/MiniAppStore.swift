import Foundation
#if canImport(os)
import os
#endif

/// Mini-app manifests as JSON files (`<id>.json`) in the App Group, so the app, its widgets and
/// later generators share them.
public struct MiniAppStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static var shared: MiniAppStore {
        MiniAppStore(directory: OrbitShared.containerURL.appending(path: "MiniApps", directoryHint: .isDirectory))
    }

    /// All readable manifests, sorted by name. Files that do not decode are logged and skipped.
    public func all() -> [MiniAppManifest] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap(Self.read)
            .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    public func manifest(id: String) -> MiniAppManifest? {
        let file = url(for: id)
        guard MiniAppValidator.isValidID(id), FileManager.default.fileExists(atPath: file.path) else { return nil }
        return Self.read(file)
    }

    private static func read(_ file: URL) -> MiniAppManifest? {
        do {
            return try MiniAppManifest.decode(Data(contentsOf: file))
        } catch {
            #if canImport(os)
            Logger.orbit.error("Skipped mini-app \(file.lastPathComponent, privacy: .public): \(String(describing: error), privacy: .public)")
            #endif
            return nil
        }
    }

    public func save(_ manifest: MiniAppManifest) throws {
        guard MiniAppValidator.isValidID(manifest.id) else { throw MiniAppFormatError.invalidID(manifest.id) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try manifest.encoded().write(to: url(for: manifest.id), options: .atomic)
    }

    public func delete(id: String) throws {
        guard MiniAppValidator.isValidID(id) else { throw MiniAppFormatError.invalidID(id) }
        try FileManager.default.removeItem(at: url(for: id))
    }

    /// Installs built-in manifests that are missing or older than the bundled copy.
    /// Returns the ids it wrote.
    @discardableResult
    public func installBuiltins(from urls: [URL]) -> [String] {
        var installed: [String] = []
        for url in urls {
            guard let bundled = try? MiniAppManifest.decode(Data(contentsOf: url)) else { continue }
            if let existing = manifest(id: bundled.id), existing.version >= bundled.version { continue }
            if (try? save(bundled)) != nil {
                installed.append(bundled.id)
            }
        }
        return installed
    }

    /// Built-in manifests ship as `<id>.miniapp.json` resources.
    public static func builtinURLs(in bundle: Bundle) -> [URL] {
        bundle.paths(forResourcesOfType: "json", inDirectory: nil)
            .filter { $0.hasSuffix(".miniapp.json") }
            .sorted()
            .map { URL(filePath: $0) }
    }

    private func url(for id: String) -> URL {
        directory.appending(path: "\(id).json", directoryHint: .notDirectory)
    }
}

/// The latest provider values, as one JSON file in the App Group.
public struct SnapshotStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var shared: SnapshotStore {
        SnapshotStore(url: OrbitShared.containerURL.appending(path: "snapshot.json", directoryHint: .notDirectory))
    }

    public func load() -> DataSnapshot {
        guard let data = try? Data(contentsOf: url) else { return DataSnapshot() }
        return (try? Self.decoder.decode(DataSnapshot.self, from: data)) ?? DataSnapshot()
    }

    public func save(_ snapshot: DataSnapshot) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(snapshot).write(to: url, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

#if canImport(os)
extension Logger {
    static let orbit = Logger(subsystem: "dev.rudek.orbit", category: "data")
}
#endif
