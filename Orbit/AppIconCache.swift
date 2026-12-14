import Foundation
import Observation
import os
import SwiftUI
import UIKit

/// The real icons of the apps and websites shortcuts open, downloaded into Caches/AppIcons and fetched again
/// once they are older than `maxAge`. Views read them here and show the shortcut's symbol until one is there
/// (offline, not found, not in the App Store, no site icon).
@MainActor
@Observable
final class AppIconCache {
    static let shared = AppIconCache()
    static let maxAge: TimeInterval = 30 * 24 * 60 * 60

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

    /// Shows the cached icon; fetches one when there is none or it is older than `maxAge`. A failed refresh keeps
    /// the old icon.
    private func show(_ artwork: Artwork, page: URL) {
        guard loading.insert(artwork).inserted else { return }
        Task {
            defer { loading.remove(artwork) }
            let cached = file(artwork)
            let website = artwork.isWebsite
            let stored = await Task.detached { () -> (DecodedIcon, Date)? in
                guard let data = try? Data(contentsOf: cached), let icon = DecodedIcon(data, website: website) else { return nil }
                let modified = (try? cached.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                return (icon, modified ?? .distantPast)
            }.value
            if let (icon, modified) = stored {
                keep(icon, as: artwork)
                guard Date.now.timeIntervalSince(modified) > Self.maxAge else { return }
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
              let artworkURL = app.artworkURL, let data = try? await Self.get(artworkURL),
              let icon = await Task.detached(operation: { DecodedIcon(data, website: false) }).value else {
            Logger.orbit.info("No App Store icon for \(id, privacy: .public)")
            return
        }
        keep(icon, as: .appStore(id))
        save(data, as: .appStore(id))
    }

    private func fetchWebsite(_ host: String, page: URL) async {
        guard let (data, icon) = await Task.detached(operation: { await WebsiteIconFetch.icon(page: page) }).value else {
            Logger.orbit.info("No website icon for \(host, privacy: .public)")
            return
        }
        keep(icon, as: .website(host))
        save(data, as: .website(host))
    }

    private func keep(_ icon: DecodedIcon, as artwork: Artwork) {
        icons[artwork] = Icon(image: Image(uiImage: icon.image), onTile: icon.onTile)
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
}

private extension Artwork {
    var isWebsite: Bool {
        if case .website = self { true } else { false }
    }
}

/// An icon decoded off the main actor, ready to draw.
private struct DecodedIcon: Sendable {
    let image: UIImage
    /// The shorter side in pixels.
    let pixels: CGFloat
    let onTile: Bool

    /// nil when the data is no image. A website icon goes on a light tile when it is small or its corners are
    /// see-through; one that fills its square (most touch icons) is drawn to the edges, alpha channel or not.
    init?(_ data: Data, website: Bool) {
        guard let image = UIImage(data: data) else { return nil }
        self.image = image.preparingForDisplay() ?? image
        pixels = min(image.size.width, image.size.height) * image.scale
        onTile = website && (pixels < 120 || image.cgImage.map(Self.hasClearCorners) == true)
    }

    /// Draws the image at 8×8 and looks at the alpha of the four corners.
    static func hasClearCorners(_ image: CGImage) -> Bool {
        guard [.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(image.alphaInfo) else { return false }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return true }
        return [0, side - 1, side * (side - 1), side * side - 1].contains { pixels[$0 * 4 + 3] < 250 }
    }
}

/// Finds a website's icon within `WebIcon`'s limits: the page's icon links, then the best icon that loads and is
/// big enough, from the page's own site only, without cookies, `timeout` seconds for the whole lookup.
private enum WebsiteIconFetch {
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    static func icon(page: URL) async -> (Data, DecodedIcon)? {
        await withTaskGroup(of: (Data, DecodedIcon)?.self) { group in
            group.addTask { await search(page: page) }
            group.addTask {
                try? await Task.sleep(for: .seconds(WebIcon.timeout))
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    private static func search(page: URL) async -> (Data, DecodedIcon)? {
        var links: [WebIcon.Link] = []
        if let (data, final) = try? await limited(page, partial: true) {
            links = WebIcon.links(in: String(decoding: data, as: UTF8.self), base: final)
        }
        for url in WebIcon.candidates(links, page: page) {
            guard !Task.isCancelled else { return nil }
            guard let (data, _) = try? await limited(url, partial: false), let icon = DecodedIcon(data, website: true),
                  icon.pixels >= CGFloat(WebIcon.minimumPixels) else { continue }
            return (data, icon)
        }
        return nil
    }

    /// A page or an icon: at most `maxRedirects` redirects within the site and `maxBytes` (an icon fails there).
    /// A page is read up to its `</head>`, where the icon links end, or cut at `maxBytes`.
    private static func limited(_ url: URL, partial: Bool) async throws -> (Data, URL) {
        let request = URLRequest(url: url, timeoutInterval: WebIcon.timeout)
        let (bytes, response) = try await session.bytes(for: request, delegate: SameSiteRedirects(origin: url))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, let final = http.url,
              WebIcon.sameSite(final, url) else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < WebIcon.maxBytes else {
                if partial { break }
                throw URLError(.dataLengthExceedsMaximum)
            }
            data.append(byte)
            if partial, byte == UInt8(ascii: ">"), WebIcon.endsHead(data) { break }
        }
        return (data, final)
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
