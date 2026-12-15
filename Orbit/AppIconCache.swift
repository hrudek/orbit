import Foundation
import Observation
import os
import SwiftUI
import UIKit

@MainActor
@Observable
final class AppIconCache {
    static let shared = AppIconCache()
    static let maxAge: TimeInterval = 30 * 24 * 60 * 60

    struct Icon {
        let image: Image
        let onTile: Bool
    }

    private var icons: [Artwork: Icon] = [:]
    @ObservationIgnored private var loading: Set<Artwork> = []
    @ObservationIgnored private var askedSites: Set<String> = []
    @ObservationIgnored private let folder = URL.cachesDirectory.appending(path: "AppIcons", directoryHint: .isDirectory)

    func icon(_ artwork: Artwork) -> Icon? {
        icons[artwork]
    }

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

private struct DecodedIcon: Sendable {
    let image: UIImage
    let pixels: CGFloat
    let onTile: Bool

    init?(_ data: Data, website: Bool) {
        guard let image = UIImage(data: data) else { return nil }
        self.image = image.preparingForDisplay() ?? image
        pixels = min(image.size.width, image.size.height) * image.scale
        onTile = website && (pixels < 120 || image.cgImage.map(Self.hasClearCorners) == true)
    }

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
