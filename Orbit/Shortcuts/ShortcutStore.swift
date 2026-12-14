import Foundation
#if canImport(os)
import os
#endif

/// The shortcuts as one JSON file (`Shortcuts.json`) in the App Group, next to the mini-apps' folder.
/// Shortcuts stay on this iPhone for now; Executor does not sync them yet.
struct ShortcutStore: Sendable {
    static let formatVersion = 1
    let file: URL

    init(file: URL) {
        self.file = file
    }

    static var shared: ShortcutStore {
        ShortcutStore(file: OrbitShared.containerURL.appending(path: "Shortcuts.json", directoryHint: .notDirectory))
    }

    private struct Document: Codable {
        var formatVersion: Int
        var shortcuts: [Lenient]
    }

    /// One entry that may not decode (a newer format): skipped, not fatal for the rest.
    private struct Lenient: Codable {
        var shortcut: AppShortcut?

        init(_ shortcut: AppShortcut) {
            self.shortcut = shortcut
        }

        init(from decoder: any Decoder) throws {
            shortcut = try? AppShortcut(from: decoder)
        }

        func encode(to encoder: any Encoder) throws {
            try shortcut?.encode(to: encoder)
        }
    }

    /// All readable shortcuts, by name. A missing file is no shortcuts.
    func all() -> [AppShortcut] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        do {
            let document = try JSONDecoder().decode(Document.self, from: data)
            return document.shortcuts.compactMap(\.shortcut)
                .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
        } catch {
            #if canImport(os)
            Logger.orbit.error("Skipped the shortcuts file: \(String(describing: error), privacy: .public)")
            #endif
            return []
        }
    }

    func shortcut(id: String) -> AppShortcut? {
        all().first { $0.id == id }
    }

    /// Adds the shortcut, or replaces the one with its id.
    func save(_ shortcut: AppShortcut) throws {
        var shortcuts = all()
        if let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) {
            shortcuts[index] = shortcut
        } else {
            shortcuts.append(shortcut)
        }
        try write(shortcuts)
    }

    func delete(id: String) throws {
        try write(all().filter { $0.id != id })
    }

    private func write(_ shortcuts: [AppShortcut]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let document = Document(formatVersion: Self.formatVersion, shortcuts: shortcuts.map(Lenient.init))
        try encoder.encode(document).write(to: file, options: .atomic)
    }
}
