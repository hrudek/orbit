import Foundation

/// The real icon of the App Store app a shortcut opens. iOS cannot read other apps' icons, so it comes from Apple's
/// public iTunes Search API, looked up by App Store id: the catalog's, or one the person chose from a search.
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

        /// The small icon for a list of results.
        var thumbnailURL: URL? {
            (artworkUrl100 ?? artworkUrl512).flatMap(URL.init(string:))
        }

        var name: String { trackName ?? "App \(trackId)" }

        /// Who makes it: the seller, else the developer account.
        var developer: String? { sellerName ?? artistName }
    }

    /// How many results a search offers to choose from.
    static let searchLimit = 5

    private struct Response: Decodable {
        var results: [App]
    }

    static func apps(from data: Data) throws -> [App] {
        try JSONDecoder().decode(Response.self, from: data).results
    }

    /// `https://itunes.apple.com/lookup?id=…&country=…`.
    static func lookupURL(id: Int, country: String) -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [URLQueryItem(name: "country", value: storefront(country)),
                                  URLQueryItem(name: "id", value: String(id))]
        return components?.url
    }

    /// `https://itunes.apple.com/search?term=…&entity=software&country=…&limit=5`: only when the person asks.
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

    /// "A", "B", … for the results the person chooses from.
    static func letter(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + index)))
    }

    /// The result a reply such as "B", "b." or "(c)" picks out of `count`; nil for anything else.
    static func index(ofLetter reply: String, count: Int) -> Int? {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).uppercased()
        guard text.count == 1, let scalar = text.unicodeScalars.first, (65..<65 + count).contains(Int(scalar.value)) else {
            return nil
        }
        return Int(scalar.value) - 65
    }

    /// A region code as the API takes it ("DE" is `de`); anything else is the US store.
    static func storefront(_ region: String) -> String {
        let code = region.lowercased()
        return code.count == 2 && code.allSatisfy { $0.isASCII && $0.isLetter } ? code : "us"
    }
}

extension AppShortcut {
    /// Whether the App Store icon shows instead of `icon`.
    var showsAppIcon: Bool { usesOwnIcon != true }

    /// The catalog app this shortcut opens: a link's by its scheme only ("Mail" opening `protonmail://` is not
    /// Apple Mail), a Shortcuts-app shortcut's by its exact name.
    var catalogEntry: ShortcutCatalogEntry? {
        switch target {
        case .url:
            url.flatMap(ShortcutCatalog.entry(for:))
        case .shortcut(let runs):
            ShortcutCatalog.entry(exactly: name) ?? ShortcutCatalog.entry(exactly: runs)
        }
    }

    /// The App Store app whose icon shows: the one the person chose, else the catalog's; nil when `icon` shows.
    var appIconID: Int? {
        showsAppIcon ? appStoreID ?? catalogEntry?.appStoreID : nil
    }

    /// Shows the icon of the App Store app the person chose.
    mutating func useAppIcon(_ id: Int) {
        appStoreID = id
        usesOwnIcon = nil
    }

    /// "No app icon": forgets the chosen app and shows `icon`.
    mutating func dropAppIcon() {
        appStoreID = nil
        usesOwnIcon = true
    }
}
