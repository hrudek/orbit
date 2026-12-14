import Foundation
import Observation
import os
import SwiftUI
import UIKit

/// The real icons of the apps and websites shortcuts open, downloaded once into Caches/AppIcons. Views read them
/// here and show the shortcut's symbol until one is there (offline, not found, not in the App Store, no site icon).
@MainActor
@Observable
final class AppIconCache {
    static let shared = AppIconCache()

    struct Icon {
        let image: Image
        /// Small or see-through: drawn smaller on a light tile rather than to the edges.
        let onTile: Bool
    }

    private var icons: [Artwork: Icon] = [:]
    @ObservationIgnored private var loading: Set<Artwork> = []
    /// Sites asked this launch, found or not: asked again on the next launch.
    @ObservationIgnored private var askedSites: Set<String> = []
    @ObservationIgnored private let folder = URL.cachesDirectory.appending(path: "AppIcons", directoryHint: .isDirectory)

    func icon(_ artwork: Artwork) -> Icon? {
        icons[artwork]
    }

    /// Reads or fetches the icons these shortcuts lack, without blocking: from disk, else by App Store id or from
    /// the shortcut's own website.
    func load(_ shortcuts: [AppShortcut]) {
        for shortcut in shortcuts {
            guard let artwork = shortcut.artwork, icons[artwork] == nil, let page = shortcut.url else { continue }
            show(artwork, page: page)
        }
    }

    private func show(_ artwork: Artwork, page: URL) {
        guard loading.insert(artwork).inserted else { return }
        Task {
            defer { loading.remove(artwork) }
            let cached = file(artwork)
            if let data = await Task.detached(operation: { try? Data(contentsOf: cached) }).value, keep(data, as: artwork) {
                return
            }
            switch artwork {
            case .appStore(let id):
                await fetchAppStore(id)
            case .website(let host):
                guard askedSites.insert(host).inserted else { return }
                await fetchWebsite(host, page: page)
            }
        }
    }

    private func fetchAppStore(_ id: Int) async {
        guard let url = AppStoreIcon.lookupURL(id: id, country: Self.region),
              let app = try? await AppStoreIcon.apps(from: Self.get(url)).first(where: { $0.trackId == id }),
              let artworkURL = app.artworkURL, let data = try? await Self.get(artworkURL), keep(data, as: .appStore(id)) else {
            Logger.orbit.info("No App Store icon for \(id, privacy: .public)")
            return
        }
        save(data, as: .appStore(id))
    }

    /// The page's icon links, then the best icon that loads and is big enough. Only the page's own site is asked.
    private func fetchWebsite(_ host: String, page: URL) async {
        var links: [WebIcon.Link] = []
        if let (data, final) = try? await Self.limited(page, partial: true) {
            links = WebIcon.links(in: String(decoding: data, as: UTF8.self), base: final)
        }
        for url in WebIcon.candidates(links, page: page) {
            guard let (data, _) = try? await Self.limited(url, partial: false), let image = UIImage(data: data),
                  min(image.size.width, image.size.height) * image.scale >= CGFloat(WebIcon.minimumPixels),
                  keep(data, as: .website(host)) else { continue }
            return save(data, as: .website(host))
        }
        Logger.orbit.info("No website icon for \(host, privacy: .public)")
    }

    /// Shows the image; false when the data is no image.
    private func keep(_ data: Data, as artwork: Artwork) -> Bool {
        guard let image = UIImage(data: data) else { return false }
        let pixels = min(image.size.width, image.size.height) * image.scale
        let alpha = image.cgImage.map { [.first, .last, .premultipliedFirst, .premultipliedLast].contains($0.alphaInfo) } ?? false
        var onTile = false
        if case .website = artwork { onTile = pixels < 120 || alpha }
        icons[artwork] = Icon(image: Image(uiImage: image), onTile: onTile)
        return true
    }

    private func save(_ data: Data, as artwork: Artwork) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(artwork), options: .atomic)
    }

    private func file(_ artwork: Artwork) -> URL {
        let name = switch artwork {
        case .appStore(let id): String(id)
        case .website(let host): "site-" + host
        }
        return folder.appending(path: name, directoryHint: .notDirectory)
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

    /// A website's page or icon within `WebIcon`'s limits: its own site only, at most `maxRedirects` redirects,
    /// `maxBytes` (a page is cut there, an icon fails) and `timeout` seconds in all.
    private static func limited(_ url: URL, partial: Bool) async throws -> (Data, URL) {
        try await withThrowingTaskGroup(of: (Data, URL).self) { group in
            group.addTask {
                let request = URLRequest(url: url, timeoutInterval: WebIcon.timeout)
                let (bytes, response) = try await URLSession.shared.bytes(for: request, delegate: SameSiteRedirects(origin: url))
                guard let http = response as? HTTPURLResponse, http.statusCode == 200, let final = http.url,
                      WebIcon.sameSite(final, url) else { throw URLError(.badServerResponse) }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < WebIcon.maxBytes else {
                        if partial { break }
                        throw URLError(.dataLengthExceedsMaximum)
                    }
                    data.append(byte)
                }
                return (data, final)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(WebIcon.timeout))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw URLError(.unknown) }
            return first
        }
    }
}

/// Follows at most `WebIcon.maxRedirects` redirects, and only within the site the request started on.
private final class SameSiteRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let origin: URL
    private var count = 0

    init(origin: URL) {
        self.origin = origin
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        count += 1
        guard count <= WebIcon.maxRedirects, let url = request.url, WebIcon.sameSite(url, origin) else { return nil }
        return request
    }
}
