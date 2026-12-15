import Foundation

// iOS cannot read other apps' icons, so they come from the public iTunes Search API.
enum AppStoreIcon {
    struct App: Decodable, Hashable, Sendable {
        let trackId: Int
        var trackName: String?
        var sellerName: String?
        var artistName: String?
        var artworkUrl512: String?
        var artworkUrl100: String?

        var artworkURL: URL? {
            (artworkUrl512 ?? artworkUrl100).flatMap(URL.init(string:))
        }

        var thumbnailURL: URL? {
            (artworkUrl100 ?? artworkUrl512).flatMap(URL.init(string:))
        }

        var name: String { trackName ?? "App \(trackId)" }

        var developer: String? { sellerName ?? artistName }
    }

    static let searchLimit = 5

    private struct Response: Decodable {
        var results: [App]
    }

    static func apps(from data: Data) throws -> [App] {
        try JSONDecoder().decode(Response.self, from: data).results
    }

    static func lookupURL(id: Int, country: String) -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [URLQueryItem(name: "country", value: storefront(country)),
                                  URLQueryItem(name: "id", value: String(id))]
        return components?.url
    }

    static func searchURL(query: String, country: String) -> URL? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [URLQueryItem(name: "country", value: storefront(country)),
                                  URLQueryItem(name: "entity", value: "software"),
                                  URLQueryItem(name: "limit", value: String(searchLimit)),
                                  URLQueryItem(name: "term", value: query)]
        return components?.url
    }

    static func letter(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + index)))
    }

    static func index(ofLetter reply: String, count: Int) -> Int? {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).uppercased()
        guard text.count == 1, let scalar = text.unicodeScalars.first, (65..<65 + count).contains(Int(scalar.value)) else {
            return nil
        }
        return Int(scalar.value) - 65
    }

    static func storefront(_ region: String) -> String {
        let code = region.lowercased()
        return code.count == 2 && code.allSatisfy { $0.isASCII && $0.isLetter } ? code : "us"
    }
}

extension AppShortcut {
    var showsAppIcon: Bool { usesOwnIcon != true }

    var catalogEntry: ShortcutCatalogEntry? {
        switch target {
        case .url:
            url.flatMap(ShortcutCatalog.entry(for:))
        case .shortcut(let runs):
            ShortcutCatalog.entry(exactly: name) ?? ShortcutCatalog.entry(exactly: runs)
        }
    }

    var appIconID: Int? {
        showsAppIcon ? appStoreID ?? catalogEntry?.appStoreID : nil
    }

    mutating func useAppIcon(_ id: Int) {
        appStoreID = id
        usesOwnIcon = nil
    }

    mutating func dropAppIcon() {
        appStoreID = nil
        usesOwnIcon = true
    }
}
