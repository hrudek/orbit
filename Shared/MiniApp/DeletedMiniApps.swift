import Foundation

/// Mini-apps deleted on this phone, so they can be restored: the last manifest of each, when it was deleted and
/// who published it (a T3 Code build keeps its code in the T3 project; restoring keeps its edits going there).
/// Newest first, one entry per id, at most `limit` entries and `byteLimit` bytes; the oldest go first.
/// Only this phone keeps them.
public struct DeletedMiniApps: Sendable {
    public static let limit = 30
    public static let byteLimit = 20 * 1024 * 1024

    public struct Entry: Codable, Hashable, Sendable, Identifiable {
        public var manifest: MiniAppManifest
        public var deletedAt: Date
        /// The source it was synced with, e.g. "t3-code orbit-build …"; nil for an app only on this phone.
        public var source: String?

        public var id: String { manifest.id }

        public init(manifest: MiniAppManifest, deletedAt: Date, source: String?) {
            self.manifest = manifest
            self.deletedAt = deletedAt
            self.source = source
        }
    }

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var shared: DeletedMiniApps {
        DeletedMiniApps(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "DeletedMiniApps.json", directoryHint: .notDirectory))
    }

    /// Newest first.
    public func entries() -> [Entry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    public func entry(id: String) -> Entry? {
        entries().first { $0.id == id }
    }

    /// Keeps the app as the newest entry, replacing an older one with its id.
    public func record(_ manifest: MiniAppManifest, source: String?, at date: Date = .now) throws {
        let entry = Entry(manifest: manifest, deletedAt: date, source: source)
        try write([entry] + entries().filter { $0.id != manifest.id })
    }

    public func remove(id: String) throws {
        let all = entries()
        guard all.contains(where: { $0.id == id }) else { return }
        try write(all.filter { $0.id != id })
    }

    private func write(_ entries: [Entry]) throws {
        var kept = Array(entries.prefix(Self.limit))
        var data = try JSONEncoder().encode(kept)
        while data.count > Self.byteLimit, kept.count > 1 {
            kept.removeLast()
            data = try JSONEncoder().encode(kept)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
