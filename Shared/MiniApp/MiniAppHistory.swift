import Foundation

/// Earlier versions of each mini-app, so an AI edit can be undone: one JSON file per app id, newest first,
/// at most `limit` entries. Only this phone keeps them; Executor sees a restore as a normal save.
public struct MiniAppHistory: Sendable {
    public static let limit = 5

    public struct Entry: Codable, Hashable, Sendable, Identifiable {
        public var savedAt: Date
        public var manifest: MiniAppManifest

        public var id: Date { savedAt }

        public init(savedAt: Date, manifest: MiniAppManifest) {
            self.savedAt = savedAt
            self.manifest = manifest
        }
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static var shared: MiniAppHistory {
        MiniAppHistory(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "MiniAppHistory", directoryHint: .isDirectory))
    }

    /// Newest first.
    public func entries(id: String) -> [Entry] {
        guard MiniAppValidator.isValidID(id), let data = try? Data(contentsOf: url(for: id)) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    /// Keeps `manifest` as the newest earlier version of its app, dropping the oldest past `limit`.
    public func record(_ manifest: MiniAppManifest, at date: Date = .now) throws {
        try write(Array(([Entry(savedAt: date, manifest: manifest)] + entries(id: manifest.id)).prefix(Self.limit)), id: manifest.id)
    }

    /// A restore: `entry` leaves the history and `current`, the version it replaces, becomes the newest entry, so a
    /// full history keeps `limit` entries.
    public func swap(_ entry: Entry, for current: MiniAppManifest, at date: Date = .now) throws {
        let rest = entries(id: entry.manifest.id).filter { $0 != entry }
        try write(Array(([Entry(savedAt: date, manifest: current)] + rest).prefix(Self.limit)), id: entry.manifest.id)
    }

    public func delete(id: String) throws {
        guard MiniAppValidator.isValidID(id) else { throw MiniAppFormatError.invalidID(id) }
        try? FileManager.default.removeItem(at: url(for: id))
    }

    /// The entry's manifest saved over `current`: same id, the next version.
    public static func restoring(_ entry: Entry, over current: MiniAppManifest) -> MiniAppManifest {
        var manifest = entry.manifest
        manifest.id = current.id
        manifest.version = current.version + 1
        return manifest
    }

    private func write(_ entries: [Entry], id: String) throws {
        guard MiniAppValidator.isValidID(id) else { throw MiniAppFormatError.invalidID(id) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: url(for: id), options: .atomic)
    }

    private func url(for id: String) -> URL {
        directory.appending(path: "\(id).json", directoryHint: .notDirectory)
    }
}
