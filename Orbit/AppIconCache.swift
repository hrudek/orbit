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
    @ObservationIgnored private var loading: Set<Int> = []
    /// Names searched this launch, found or not: searched again on the next launch.
    @ObservationIgnored private var searched: Set<String> = []
    @ObservationIgnored private let folder = URL.cachesDirectory.appending(path: "AppIcons", directoryHint: .isDirectory)
    /// Screenshots and demos show the symbols (launch argument `-OrbitDemoData YES`).
    @ObservationIgnored private let demoMode = UserDefaults.standard.bool(forKey: "OrbitDemoData")

    func image(_ id: Int) -> Image? {
        _ = arrivals
        return images[id].map(Image.init(uiImage:))
    }

    /// Reads or fetches the icons these shortcuts lack, without blocking: from disk, by id, or by a search for the
    /// name. `found` gets each shortcut whose search matched an App Store app, with `appStoreID` set, to save.
    func load(_ shortcuts: [AppShortcut], found: @escaping @MainActor @Sendable (AppShortcut) -> Void) {
        guard !demoMode else { return }
        for shortcut in shortcuts {
            if let id = shortcut.appIconID {
                if images[id] == nil { show(id) }
            } else if shortcut.searchesAppStore, searched.insert(shortcut.name).inserted {
                Task { await search(shortcut, found: found) }
            }
        }
    }

    private func show(_ id: Int) {
        guard loading.insert(id).inserted else { return }
        Task {
            defer { loading.remove(id) }
            let cached = file(id)
            if let data = await Task.detached(operation: { try? Data(contentsOf: cached) }).value,
               let image = UIImage(data: data) {
                keep(image, id)
                return
            }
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
              let app = AppStoreIcon.match(apps, name: shortcut.name, scheme: shortcut.scheme) else { return }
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
        keep(image, app.trackId)
    }

    private func keep(_ image: UIImage, _ id: Int) {
        images[id] = image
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
