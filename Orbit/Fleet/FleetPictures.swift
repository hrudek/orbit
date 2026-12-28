import Foundation
import Observation

/// The machines' photos from the `picture` tool of the Executor app `orbit-fleet` (docs/fleet.md), kept on the phone as files. An id
/// names one content, so a file never changes: another picture has another id.
@MainActor
@Observable
final class FleetPictures {
    nonisolated static let tool = "tools.orbit-fleet.picture"

    private var stored: Set<String>
    @ObservationIgnored private var loading = false
    @ObservationIgnored private let folder: URL

    init(folder: URL) {
        self.folder = folder
        stored = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter(Self.isID)
    }

    /// An id becomes a file name, so it is only lowercase letters, digits and hyphens.
    nonisolated static func isID(_ text: String) -> Bool {
        (1...80).contains(text.utf8.count) && text.utf8.allSatisfy {
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0)
                || $0 == UInt8(ascii: "-")
        }
    }

    /// The picture's file, nil until it is loaded.
    func file(_ id: String?) -> URL? {
        id.flatMap { stored.contains($0) ? url($0) : nil }
    }

    /// Loads the wanted pictures that are missing, then removes the others. `wanted` is asked again after every answer,
    /// because the account or the report can change meanwhile. A failure ends it; the next report tries again.
    func load(wanted: () -> Set<String>, get: (String) async throws -> JSONValue) async throws {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        for id in wanted().subtracting(stored).sorted() {
            let answer = try await get(id)
            guard wanted().contains(id), let data = answer["data"]?.string.flatMap({ Data(base64Encoded: $0) }), !data.isEmpty else { continue }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url(id), options: .atomic)
            stored.insert(id)
        }
        for id in stored.subtracting(wanted()) { remove(id) }
    }

    func removeAll() {
        for id in stored { remove(id) }
    }

    private func remove(_ id: String) {
        try? FileManager.default.removeItem(at: url(id))
        stored.remove(id)
    }

    private func url(_ id: String) -> URL { folder.appending(path: id, directoryHint: .notDirectory) }
}
