import Foundation

/// The real icon of the App Store app a shortcut opens. iOS cannot read other apps' icons, so it comes from Apple's
/// public iTunes Search API: a lookup by App Store id, or a search by the shortcut's name.
enum AppStoreIcon {
    struct App: Decodable, Hashable, Sendable {
        let trackId: Int
        let trackName: String
        var bundleId: String?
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

    /// `https://itunes.apple.com/search?term=…&entity=software&country=…&limit=10`.
    static func searchURL(name: String, country: String) -> URL? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return url("search", ["term": name, "entity": "software", "country": storefront(country), "limit": "10"])
    }

    /// `https://itunes.apple.com/lookup?id=…&country=…`.
    static func lookupURL(id: Int, country: String) -> URL? {
        url("lookup", ["id": String(id), "country": storefront(country)])
    }

    /// A region code as the API takes it ("DE" is `de`); anything else is the US store.
    static func storefront(_ region: String) -> String {
        let code = region.lowercased()
        return code.count == 2 && code.allSatisfy { $0.isASCII && $0.isLetter } ? code : "us"
    }

    /// The top search result when it is clearly the app, else nil: its name starts with `name` as whole words
    /// ("Overcast Podcast App", "komoot - Wandern und Radfahren"), no other result's name does, and one part of its
    /// bundle id is the name or the link's scheme (`fm.overcast.overcast`). So generic names ("Bank" finds
    /// `com.bankofamerica.BofA`, "Timer" finds "Timer Plus") and shared ones ("Ivory": a piano app, a Mastodon app,
    /// games) get no icon.
    static func match(_ apps: [App], name: String, scheme: String?) -> App? {
        let nameWords = words(name)
        let key = nameWords.joined()
        let named = apps.filter { words($0.trackName).starts(with: nameWords) }
        guard !key.isEmpty, let top = apps.first, named.count == 1, named[0] == top else { return nil }
        let parts = Set((top.bundleId ?? "").lowercased().split(separator: ".").map(String.init))
        return parts.contains(key) || scheme.map { parts.contains($0.lowercased()) } == true ? top : nil
    }

    private static func words(_ text: String) -> [String] {
        PromptWords(text).all.filter { !["app", "apps", "the"].contains($0) }
    }

    private static func url(_ path: String, _ query: [String: String]) -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/\(path)")
        components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components?.url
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

    /// The App Store app whose icon shows: the one a search found, else the catalog's, nil when `icon` shows.
    var appIconID: Int? {
        guard showsAppIcon else { return nil }
        return appStoreID ?? catalogEntry?.appStoreID
    }

    /// A link to an app outside the catalog whose App Store app is not known yet. Catalog apps use their checked
    /// id (a search for "Wallet" finds a budgeting app); a shortcut in the Shortcuts app and a web link are no app to
    /// search for.
    var searchesAppStore: Bool {
        guard showsAppIcon, appStoreID == nil, case .url = target, let scheme, scheme != "http", scheme != "https" else {
            return false
        }
        return catalogEntry == nil
    }
}
