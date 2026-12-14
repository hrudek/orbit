import Foundation

/// The real icon of the App Store app a shortcut opens. iOS cannot read other apps' icons, so it comes from Apple's
/// public iTunes Search API, looked up by the catalog's App Store id. Apps outside the catalog keep their symbol.
enum AppStoreIcon {
    struct App: Decodable, Sendable {
        let trackId: Int
        var artworkUrl512: String?
        var artworkUrl100: String?

        var artworkURL: URL? {
            (artworkUrl512 ?? artworkUrl100).flatMap(URL.init(string:))
        }
    }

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

    /// The catalog app's App Store id, whose icon shows; nil when `icon` shows.
    var appIconID: Int? {
        showsAppIcon ? catalogEntry?.appStoreID : nil
    }
}
