import Foundation
import Observation
import os
import SwiftUI
import UIKit

/// The App Store icons of the apps shortcuts open, downloaded once into Caches/AppIcons. Views read them here and
/// show the shortcut's symbol until one is there (offline, not found, not in the App Store).
@MainActor
@Observable
final class AppIconCache {
    static let shared = AppIconCache()

    /// Bumped when an icon arrives, so views that asked for it draw again.
    private var arrivals = 0
    @ObservationIgnored private var images: [Int: UIImage] = [:]
    @ObservationIgnored private var notOnDisk: Set<Int> = []
    @ObservationIgnored private var loading: Set<Int> = []
    /// Names searched this launch, found or not: searched again on the next launch.
    @ObservationIgnored private var searched: Set<String> = []
    @ObservationIgnored private let folder = URL.cachesDirectory.appending(path: "AppIcons", directoryHint: .isDirectory)

    func image(_ id: Int) -> Image? {
        _ = arrivals
        return stored(id).map(Image.init(uiImage:))
    }

    /// Fetches the icons these shortcuts lack, without blocking: by id, or by a search for the name. `found` gets
    /// each shortcut whose search matched an App Store app, with `appStoreID` set, to save.
    func load(_ shortcuts: [AppShortcut], found: @escaping @MainActor @Sendable (AppShortcut) -> Void) {
        for shortcut in shortcuts {
            if let id = shortcut.appIconID {
                if stored(id) == nil { fetch(id) }
            } else if shortcut.searchesAppStore, searched.insert(shortcut.name).inserted {
                Task { await search(shortcut, found: found) }
            }
        }
    }

    private func stored(_ id: Int) -> UIImage? {
        if let image = images[id] { return image }
        guard !notOnDisk.contains(id) else { return nil }
        guard let image = UIImage(contentsOfFile: file(id).path) else {
            notOnDisk.insert(id)
            return nil
        }
        images[id] = image
        return image
    }

    private func fetch(_ id: Int) {
        guard loading.insert(id).inserted else { return }
        Task {
            defer { loading.remove(id) }
            guard let url = AppStoreIcon.lookupURL(id: id, country: Self.region),
                  let app = try? await AppStoreIcon.apps(from: Self.get(url)).first(where: { $0.trackId == id }) else {
                Logger.orbit.info("No App Store icon for \(id, privacy: .public)")
                return
            }
            await download(app)
        }
    }

    private func search(_ shortcut: AppShortcut, found: @MainActor @Sendable (AppShortcut) -> Void) async {
        guard let url = AppStoreIcon.searchURL(name: shortcut.name, country: Self.region),
              let apps = try? await AppStoreIcon.apps(from: Self.get(url)),
              let app = AppStoreIcon.match(apps, names: [shortcut.name]) else { return }
        var matched = shortcut
        matched.appStoreID = app.trackId
        found(matched)
        guard loading.insert(app.trackId).inserted else { return }
        defer { loading.remove(app.trackId) }
        await download(app)
    }

    private func download(_ app: AppStoreIcon.App) async {
        guard let url = app.artworkURL, let data = try? await Self.get(url), let image = UIImage(data: data) else {
            Logger.orbit.info("Could not download the App Store icon of \(app.trackId, privacy: .public)")
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(app.trackId), options: .atomic)
        images[app.trackId] = image
        notOnDisk.remove(app.trackId)
        arrivals += 1
    }

    private func file(_ id: Int) -> URL {
        folder.appending(path: String(id), directoryHint: .notDirectory)
    }

    private static var region: String {
        Locale.current.region?.identifier ?? "us"
    }

    private static func get(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
