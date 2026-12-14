import Foundation

/// The real icon of the App Store app a shortcut opens. iOS cannot read other apps' icons, so it comes from Apple's
/// public iTunes Search API: a lookup by App Store id, or a search by the shortcut's name.
enum AppStoreIcon {
    struct App: Decodable, Hashable, Sendable {
        let trackId: Int
        let trackName: String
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

    /// The search result that is the app with one of these names, or nil when none is clearly it: its name
    /// ("WhatsApp"), its name before a subtitle ("T3 Code - Remote Claude & more", "Claude by Anthropic"), or, for
    /// the top result only, its name followed by more words ("Spotify Musik und Podcasts").
    static func match(_ apps: [App], names: [String]) -> App? {
        let keys = Set(names.map(ShortcutCatalog.key).filter { !$0.isEmpty })
        guard !keys.isEmpty else { return nil }
        if let exact = apps.first(where: { keys.contains(ShortcutCatalog.key($0.trackName)) }) { return exact }
        if let titled = apps.first(where: { keys.contains(ShortcutCatalog.key(title($0.trackName))) }) { return titled }
        guard let top = apps.first else { return nil }
        let topWords = words(top.trackName)
        let startsTop = names.contains { name in
            let nameWords = words(name)
            return nameWords.joined().count >= 4 && topWords.starts(with: nameWords)
        }
        return startsTop ? top : nil
    }

    /// The name before a subtitle: "Notion: Notes, Tasks, AI" is "Notion".
    static func title(_ name: String) -> String {
        let cuts = [" - ", " – ", " — ", ": ", " | ", " by "].compactMap { name.range(of: $0)?.lowerBound }
        return cuts.min().map { String(name[..<$0]) } ?? name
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

    /// The App Store app whose icon shows: the one a search found, else the catalog's, nil when `icon` shows.
    var appIconID: Int? {
        guard showsAppIcon else { return nil }
        return appStoreID ?? catalogID.flatMap { ShortcutCatalog.entry(id: $0)?.appStoreID }
    }

    /// No App Store app is known yet and a search by name may find it. Catalog apps are never searched: an entry
    /// without an id is not in the App Store (a search for "Wallet" finds a budgeting app).
    var searchesAppStore: Bool {
        showsAppIcon && appStoreID == nil && catalogID == nil
    }
}
