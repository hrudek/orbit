import Foundation

/// A well-known app and the link that opens it, for suggestions and auto-fill.
struct ShortcutCatalogEntry: Hashable, Sendable, Identifiable {
    let id: String
    let name: String
    /// Other names people use, in English and German ("Kalender", "Twitter").
    var aliases: [String] = []
    /// What opens the app, e.g. `spotify://`.
    let url: String
    let symbol: String
    let tint: MiniAppColor
    /// false: the scheme comes from common lists, not from the app's own documentation or source, and may change.
    var verified = true

    var scheme: String {
        String(url.prefix { $0 != ":" }).lowercased()
    }

    /// A shortcut for this app.
    func shortcut(id: String) -> AppShortcut {
        AppShortcut(id: id, name: name, icon: symbol, tint: tint, target: .url(url), catalogID: self.id)
    }
}

/// The apps Orbit knows a link for. Their schemes are listed in `LSApplicationQueriesSchemes` (project.yml), so
/// `canOpenURL` can tell whether each is installed; iOS allows at most 50 there.
enum ShortcutCatalog {
    static let maxQuerySchemes = 50

    static let entries: [ShortcutCatalogEntry] = [
        // The scheme Orbit's fallback uses: a shortcut in the Shortcuts app opens any app.
        .init(id: "shortcuts", name: "Shortcuts", aliases: ["Kurzbefehle"], url: "shortcuts://",
              symbol: "square.stack.3d.up.fill", tint: .named(.indigo)),
        // Apple
        .init(id: "mail", name: "Mail", aliases: ["E-Mail", "Email"], url: "message://", symbol: "envelope.fill", tint: .named(.blue)),
        .init(id: "messages", name: "Messages", aliases: ["Nachrichten", "iMessage", "SMS"], url: "sms:",
              symbol: "message.fill", tint: .named(.green)),
        .init(id: "maps", name: "Maps", aliases: ["Karten", "Apple Maps"], url: "maps://", symbol: "map.fill", tint: .named(.green)),
        .init(id: "music", name: "Music", aliases: ["Musik", "Apple Music"], url: "music://", symbol: "music.note", tint: .named(.red)),
        .init(id: "podcasts", name: "Podcasts", url: "podcasts://", symbol: "antenna.radiowaves.left.and.right", tint: .named(.purple)),
        .init(id: "photos", name: "Photos", aliases: ["Fotos"], url: "photos-redirect://", symbol: "photo.on.rectangle",
              tint: .named(.orange)),
        .init(id: "calendar", name: "Calendar", aliases: ["Kalender"], url: "calshow://", symbol: "calendar", tint: .named(.red)),
        .init(id: "reminders", name: "Reminders", aliases: ["Erinnerungen"], url: "x-apple-reminderkit://", symbol: "checklist",
              tint: .named(.orange)),
        .init(id: "notes", name: "Notes", aliases: ["Notizen"], url: "mobilenotes://", symbol: "note.text", tint: .named(.yellow)),
        .init(id: "files", name: "Files", aliases: ["Dateien"], url: "shareddocuments://", symbol: "folder.fill", tint: .named(.blue)),
        .init(id: "health", name: "Health", aliases: ["Health-App", "Gesundheit"], url: "x-apple-health://", symbol: "heart.fill",
              tint: .named(.pink)),
        .init(id: "wallet", name: "Wallet", url: "shoebox://", symbol: "creditcard.fill", tint: .named(.gray)),
        .init(id: "home", name: "Home", aliases: ["Home-App", "Zuhause"], url: "com.apple.home://", symbol: "house.fill",
              tint: .named(.orange)),
        .init(id: "app-store", name: "App Store", url: "itms-apps://", symbol: "arrow.down.app.fill", tint: .named(.blue)),
        .init(id: "books", name: "Books", aliases: ["Bücher"], url: "ibooks://", symbol: "book.fill", tint: .named(.orange)),
        // Others. T3 Code: the production iOS app's scheme, from pingdotgg/t3code `apps/mobile/app.config.ts`.
        .init(id: "t3-code", name: "T3 Code", aliases: ["T3", "T3Code"], url: "t3code://",
              symbol: "chevron.left.forwardslash.chevron.right", tint: .named(.purple)),
        .init(id: "spotify", name: "Spotify", url: "spotify://", symbol: "music.note", tint: .named(.green)),
        .init(id: "whatsapp", name: "WhatsApp", url: "whatsapp://", symbol: "bubble.left.fill", tint: .named(.green)),
        .init(id: "telegram", name: "Telegram", url: "tg://", symbol: "paperplane.fill", tint: .named(.cyan)),
        .init(id: "signal", name: "Signal", url: "sgnl://", symbol: "bubble.left.and.bubble.right.fill", tint: .named(.blue)),
        .init(id: "instagram", name: "Instagram", url: "instagram://", symbol: "camera.fill", tint: .named(.pink)),
        .init(id: "youtube", name: "YouTube", url: "youtube://", symbol: "play.rectangle.fill", tint: .named(.red)),
        .init(id: "netflix", name: "Netflix", url: "nflx://", symbol: "film.fill", tint: .named(.red)),
        .init(id: "slack", name: "Slack", url: "slack://", symbol: "number", tint: .named(.purple)),
        .init(id: "discord", name: "Discord", url: "discord://", symbol: "gamecontroller.fill", tint: .named(.indigo)),
        .init(id: "x", name: "X", aliases: ["Twitter"], url: "twitter://", symbol: "xmark", tint: .named(.gray)),
        .init(id: "facebook", name: "Facebook", url: "fb://", symbol: "person.2.fill", tint: .named(.blue)),
        .init(id: "linkedin", name: "LinkedIn", url: "linkedin://", symbol: "briefcase.fill", tint: .named(.blue)),
        .init(id: "reddit", name: "Reddit", url: "reddit://", symbol: "bubble.left.fill", tint: .named(.orange)),
        .init(id: "google-maps", name: "Google Maps", url: "comgooglemaps://", symbol: "map.fill", tint: .named(.green)),
        .init(id: "gmail", name: "Gmail", url: "googlegmail://", symbol: "envelope.fill", tint: .named(.red)),
        .init(id: "chrome", name: "Chrome", aliases: ["Google Chrome"], url: "googlechrome://", symbol: "globe", tint: .named(.blue)),
        .init(id: "notion", name: "Notion", url: "notion://", symbol: "doc.text.fill", tint: .named(.gray)),
        .init(id: "obsidian", name: "Obsidian", url: "obsidian://", symbol: "diamond.fill", tint: .named(.purple)),
        .init(id: "things", name: "Things", aliases: ["Things 3"], url: "things:///", symbol: "checkmark.square.fill", tint: .named(.blue)),
        .init(id: "todoist", name: "Todoist", url: "todoist://", symbol: "checkmark.circle.fill", tint: .named(.red)),
        .init(id: "zoom", name: "Zoom", url: "zoomus://", symbol: "video.fill", tint: .named(.blue)),
        .init(id: "teams", name: "Microsoft Teams", aliases: ["Teams"], url: "msteams://", symbol: "person.3.fill", tint: .named(.indigo)),
        .init(id: "outlook", name: "Outlook", aliases: ["Microsoft Outlook"], url: "ms-outlook://", symbol: "envelope.fill",
              tint: .named(.blue)),
        .init(id: "uber", name: "Uber", url: "uber://", symbol: "car.fill", tint: .named(.gray)),
        .init(id: "github", name: "GitHub", url: "github://", symbol: "chevron.left.forwardslash.chevron.right", tint: .named(.gray)),
        .init(id: "1password", name: "1Password", aliases: ["One Password"], url: "onepassword://", symbol: "key.fill",
              tint: .named(.blue)),
        .init(id: "strava", name: "Strava", url: "strava://", symbol: "figure.run", tint: .named(.orange)),
        .init(id: "duolingo", name: "Duolingo", url: "duolingo://", symbol: "graduationcap.fill", tint: .named(.green)),
        .init(id: "db-navigator", name: "DB Navigator", aliases: ["Deutsche Bahn", "DB", "Bahn"], url: "dbnavigator://",
              symbol: "tram.fill", tint: .named(.red), verified: false),
        .init(id: "claude", name: "Claude", url: "claude://", symbol: "sparkles", tint: .named(.orange), verified: false),
        .init(id: "chatgpt", name: "ChatGPT", aliases: ["Chat GPT"], url: "chatgpt://", symbol: "sparkle", tint: .named(.teal),
              verified: false),
    ]

    /// The schemes for `LSApplicationQueriesSchemes`, in catalog order.
    static var querySchemes: [String] {
        var seen = Set<String>()
        return entries.map(\.scheme).filter { seen.insert($0).inserted }
    }

    static func entry(id: String) -> ShortcutCatalogEntry? {
        entries.first { $0.id == id }
    }

    /// The app a name means: its name or an alias ("T3 Code", "die T3 Code-App", "Kalender"), then a prefix
    /// ("Spoti") or one typo ("Spotfy").
    static func entry(named text: String) -> ShortcutCatalogEntry? {
        let query = key(text)
        guard !query.isEmpty else { return nil }
        if let exact = entries.first(where: { keys($0).contains(query) }) { return exact }
        guard query.count >= 4 else { return nil }
        let close = entries.filter { entry in
            keys(entry).contains { name in
                name.count >= 4 && (name.hasPrefix(query) || query.hasPrefix(name) || MiniAppResolver.similar(query, name))
            }
        }
        return close.count == 1 ? close[0] : nil
    }

    /// The entry whose link has this URL's scheme.
    static func entry(for url: URL) -> ShortcutCatalogEntry? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        return entries.first { $0.scheme == scheme }
    }

    /// The add sheet's list: every entry, or those whose name or alias contains the query.
    static func search(_ query: String) -> [ShortcutCatalogEntry] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries.filter { $0.id != "shortcuts" } }
        return entries.filter { entry in
            ([entry.name] + entry.aliases).contains { $0.localizedStandardContains(query) }
        }
    }

    /// A name as one lowercase word without "app" and articles: "die T3 Code-App" is `t3code`.
    static func key(_ text: String) -> String {
        PromptWords(text).all.filter { !ignored.contains($0) }.joined()
    }

    private static let ignored: Set<String> = ["app", "apps", "the", "a", "an", "my", "die", "der", "das", "den", "dem", "des",
                                               "meine", "meiner", "meinen", "mein"]

    private static func keys(_ entry: ShortcutCatalogEntry) -> [String] {
        ([entry.name] + entry.aliases).map(key)
    }
}
