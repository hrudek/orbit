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

    private var images: [Int: UIImage] = [:]
    @ObservationIgnored private var loading: Set<Int> = []
    @ObservationIgnored private let folder = URL.cachesDirectory.appending(path: "AppIcons", directoryHint: .isDirectory)

    func image(_ id: Int) -> Image? {
        images[id].map(Image.init(uiImage:))
    }

    /// Reads or fetches the icons these shortcuts lack, without blocking: from disk, else by App Store id.
    func load(_ shortcuts: [AppShortcut]) {
        for id in Set(shortcuts.compactMap(\.appIconID)) where images[id] == nil {
            show(id)
        }
    }

    private func show(_ id: Int) {
        guard loading.insert(id).inserted else { return }
        Task {
            defer { loading.remove(id) }
            let cached = file(id)
            if let data = await Task.detached(operation: { try? Data(contentsOf: cached) }).value,
               let image = UIImage(data: data) {
                images[id] = image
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

    private func download(_ app: AppStoreIcon.App) async {
        guard let url = app.artworkURL, let data = try? await Self.get(url), let image = UIImage(data: data) else {
            Logger.orbit.info("Could not download the App Store icon of \(app.trackId, privacy: .public)")
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(app.trackId), options: .atomic)
        images[app.trackId] = image
    }

    private func file(_ id: Int) -> URL {
        folder.appending(path: String(id), directoryHint: .notDirectory)
    }

    /// Up to `AppStoreIcon.searchLimit` App Store apps for the query, in the App Store's order.
    func search(_ query: String) async throws -> [AppStoreIcon.App] {
        guard let url = AppStoreIcon.searchURL(query: query, country: Self.region) else { return [] }
        return try await AppStoreIcon.apps(from: Self.get(url))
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
