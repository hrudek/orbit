import Foundation

struct ShortcutCatalogEntry: Hashable, Sendable, Identifiable {
    let id: String
    let name: String
    var aliases: [String] = []
    var germanAliases: [String] = []
    let url: String
    let symbol: String
    let tint: MiniAppColor
    var appStoreID: Int?
    var verified = true

    var allAliases: [String] { aliases + germanAliases }

    var scheme: String {
        String(url.prefix { $0 != ":" }).lowercased()
    }

    func shortcut(id: String) -> AppShortcut {
        AppShortcut(id: id, name: name, icon: symbol, tint: tint, target: .url(url), catalogID: self.id)
    }
}

// The schemes are listed in `LSApplicationQueriesSchemes` (project.yml); iOS allows at most 50 there.
enum ShortcutCatalog {
    static let maxQuerySchemes = 50

    static let entries: [ShortcutCatalogEntry] = [
        .init(id: "shortcuts", name: "Shortcuts", germanAliases: ["Kurzbefehle"], url: "shortcuts://",
              symbol: "square.stack.3d.up.fill", tint: .named(.indigo), appStoreID: 1462947752),
        .init(id: "mail", name: "Mail", aliases: ["E-Mail", "Email"], url: "message://",
              symbol: "envelope.fill", tint: .named(.blue), appStoreID: 1108187098),
        .init(id: "messages", name: "Messages", aliases: ["iMessage", "SMS"], germanAliases: ["Nachrichten"], url: "sms:",
              symbol: "message.fill", tint: .named(.green), appStoreID: 1146560473),
        .init(id: "maps", name: "Maps", aliases: ["Apple Maps"], germanAliases: ["Karten"], url: "maps://",
              symbol: "map.fill", tint: .named(.green), appStoreID: 915056765),
        .init(id: "music", name: "Music", aliases: ["Apple Music"], germanAliases: ["Musik"], url: "music://",
              symbol: "music.note", tint: .named(.red), appStoreID: 1108187390),
        .init(id: "podcasts", name: "Podcasts", url: "podcasts://",
              symbol: "antenna.radiowaves.left.and.right", tint: .named(.purple), appStoreID: 525463029),
        .init(id: "photos", name: "Photos", germanAliases: ["Fotos"], url: "photos-redirect://", symbol: "photo.on.rectangle",
              tint: .named(.orange), appStoreID: 1584215428),
        .init(id: "calendar", name: "Calendar", germanAliases: ["Kalender"], url: "calshow://",
              symbol: "calendar", tint: .named(.red), appStoreID: 1108185179),
        .init(id: "reminders", name: "Reminders", germanAliases: ["Erinnerungen"], url: "x-apple-reminderkit://",
              symbol: "checklist", tint: .named(.orange), appStoreID: 1108187841),
        .init(id: "notes", name: "Notes", germanAliases: ["Notizen"], url: "mobilenotes://",
              symbol: "note.text", tint: .named(.yellow), appStoreID: 1110145109),
        .init(id: "files", name: "Files", germanAliases: ["Dateien"], url: "shareddocuments://",
              symbol: "folder.fill", tint: .named(.blue), appStoreID: 1232058109),
        .init(id: "health", name: "Health", aliases: ["Health-App"], germanAliases: ["Gesundheit"], url: "x-apple-health://",
              symbol: "heart.fill", tint: .named(.pink), appStoreID: 1242545199),
        .init(id: "wallet", name: "Wallet", url: "shoebox://",
              symbol: "creditcard.fill", tint: .named(.gray), appStoreID: 1160481993),
        .init(id: "home", name: "Home", aliases: ["Home-App"], germanAliases: ["Zuhause"], url: "com.apple.home://", symbol: "house.fill",
              tint: .named(.orange), appStoreID: 1110145103),
        .init(id: "app-store", name: "App Store", url: "itms-apps://", symbol: "arrow.down.app.fill", tint: .named(.blue)),
        .init(id: "books", name: "Books", germanAliases: ["Bücher"], url: "ibooks://",
              symbol: "book.fill", tint: .named(.orange), appStoreID: 364709193),
        // From pingdotgg/t3code `apps/mobile/app.config.ts`.
        .init(id: "t3-code", name: "T3 Code", aliases: ["T3", "T3Code"], url: "t3code://",
              symbol: "chevron.left.forwardslash.chevron.right", tint: .named(.purple), appStoreID: 6787819824),
        .init(id: "spotify", name: "Spotify", url: "spotify://",
              symbol: "music.note", tint: .named(.green), appStoreID: 324684580),
        .init(id: "whatsapp", name: "WhatsApp", url: "whatsapp://",
              symbol: "bubble.left.fill", tint: .named(.green), appStoreID: 310633997),
        .init(id: "telegram", name: "Telegram", url: "tg://",
              symbol: "paperplane.fill", tint: .named(.cyan), appStoreID: 686449807),
        .init(id: "signal", name: "Signal", url: "sgnl://",
              symbol: "bubble.left.and.bubble.right.fill", tint: .named(.blue), appStoreID: 874139669),
        .init(id: "instagram", name: "Instagram", url: "instagram://",
              symbol: "camera.fill", tint: .named(.pink), appStoreID: 389801252),
        .init(id: "youtube", name: "YouTube", url: "youtube://",
              symbol: "play.rectangle.fill", tint: .named(.red), appStoreID: 544007664),
        .init(id: "netflix", name: "Netflix", url: "nflx://", symbol: "film.fill", tint: .named(.red), appStoreID: 363590051),
        .init(id: "slack", name: "Slack", url: "slack://", symbol: "number", tint: .named(.purple), appStoreID: 618783545),
        .init(id: "discord", name: "Discord", url: "discord://",
              symbol: "gamecontroller.fill", tint: .named(.indigo), appStoreID: 985746746),
        .init(id: "x", name: "X", aliases: ["Twitter"], url: "twitter://",
              symbol: "xmark", tint: .named(.gray), appStoreID: 333903271),
        .init(id: "facebook", name: "Facebook", url: "fb://",
              symbol: "person.2.fill", tint: .named(.blue), appStoreID: 284882215),
        .init(id: "linkedin", name: "LinkedIn", url: "linkedin://",
              symbol: "briefcase.fill", tint: .named(.blue), appStoreID: 288429040),
        .init(id: "reddit", name: "Reddit", url: "reddit://",
              symbol: "bubble.left.fill", tint: .named(.orange), appStoreID: 1064216828),
        .init(id: "google-maps", name: "Google Maps", url: "comgooglemaps://",
              symbol: "map.fill", tint: .named(.green), appStoreID: 585027354),
        .init(id: "gmail", name: "Gmail", url: "googlegmail://",
              symbol: "envelope.fill", tint: .named(.red), appStoreID: 422689480),
        .init(id: "chrome", name: "Chrome", aliases: ["Google Chrome"], url: "googlechrome://",
              symbol: "globe", tint: .named(.blue), appStoreID: 535886823),
        .init(id: "notion", name: "Notion", url: "notion://",
              symbol: "doc.text.fill", tint: .named(.gray), appStoreID: 1232780281),
        .init(id: "obsidian", name: "Obsidian", url: "obsidian://",
              symbol: "diamond.fill", tint: .named(.purple), appStoreID: 1557175442),
        .init(id: "things", name: "Things", aliases: ["Things 3"], url: "things:///",
              symbol: "checkmark.square.fill", tint: .named(.blue), appStoreID: 904237743),
        .init(id: "todoist", name: "Todoist", url: "todoist://",
              symbol: "checkmark.circle.fill", tint: .named(.red), appStoreID: 572688855),
        .init(id: "zoom", name: "Zoom", url: "zoomus://", symbol: "video.fill", tint: .named(.blue), appStoreID: 546505307),
        .init(id: "teams", name: "Microsoft Teams", aliases: ["Teams"], url: "msteams://",
              symbol: "person.3.fill", tint: .named(.indigo), appStoreID: 1113153706),
        .init(id: "outlook", name: "Outlook", aliases: ["Microsoft Outlook"], url: "ms-outlook://", symbol: "envelope.fill",
              tint: .named(.blue), appStoreID: 951937596),
        .init(id: "uber", name: "Uber", url: "uber://", symbol: "car.fill", tint: .named(.gray), appStoreID: 368677368),
        .init(id: "github", name: "GitHub", url: "github://",
              symbol: "chevron.left.forwardslash.chevron.right", tint: .named(.gray), appStoreID: 1477376905),
        .init(id: "1password", name: "1Password", aliases: ["One Password"], url: "onepassword://", symbol: "key.fill",
              tint: .named(.blue), appStoreID: 1511601750),
        .init(id: "strava", name: "Strava", url: "strava://",
              symbol: "figure.run", tint: .named(.orange), appStoreID: 426826309),
        .init(id: "duolingo", name: "Duolingo", url: "duolingo://",
              symbol: "graduationcap.fill", tint: .named(.green), appStoreID: 570060128),
        .init(id: "db-navigator", name: "DB Navigator", aliases: ["Deutsche Bahn", "DB", "Bahn"], url: "dbnavigator://",
              symbol: "tram.fill", tint: .named(.red), appStoreID: 343555245, verified: false),
        .init(id: "claude", name: "Claude", url: "claude://",
              symbol: "sparkles", tint: .named(.orange), appStoreID: 6473753684, verified: false),
        .init(id: "chatgpt", name: "ChatGPT", aliases: ["Chat GPT"], url: "chatgpt://",
              symbol: "sparkle", tint: .named(.teal),
              appStoreID: 6448311069, verified: false),
    ]

    static var querySchemes: [String] {
        var seen = Set<String>()
        return entries.map(\.scheme).filter { seen.insert($0).inserted }
    }

    static func entry(id: String) -> ShortcutCatalogEntry? {
        entries.first { $0.id == id }
    }

    static func entry(named text: String) -> ShortcutCatalogEntry? {
        if let exact = entry(exactly: text) { return exact }
        let query = key(text)
        guard query.count >= 4 else { return nil }
        let close = entries.filter { entry in
            keys(entry).contains { name in
                name.count >= 4 && (name.hasPrefix(query) || query.hasPrefix(name) || ShortcutMatching.similar(query, name))
            }
        }
        return close.count == 1 ? close[0] : nil
    }

    static func entry(exactly text: String) -> ShortcutCatalogEntry? {
        let query = key(text)
        guard !query.isEmpty else { return nil }
        return entries.first { keys($0).contains(query) }
    }

    static func entry(for url: URL) -> ShortcutCatalogEntry? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        return entries.first { $0.scheme == scheme }
    }

    static func search(_ query: String) -> [ShortcutCatalogEntry] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries.filter { $0.id != "shortcuts" } }
        return entries.filter { entry in
            ([entry.name] + entry.allAliases).contains { $0.localizedStandardContains(query) }
        }
    }

    static func closest(to text: String, limit: Int = 2) -> [String] {
        let words = ShortcutMatching.words(text).filter { !ignored.contains($0) }
        let queries = Set([words.joined()] + words).filter { $0.count >= 3 }
        guard !queries.isEmpty else { return [] }
        var found: [(name: String, distance: Int)] = []
        for entry in entries {
            var best: (name: String, distance: Int)?
            for label in [entry.name] + entry.germanAliases + entry.aliases {
                let name = key(label)
                for query in queries {
                    let distance = ShortcutMatching.distance(query, name)
                    if distance <= 2, distance * 3 <= name.count, distance < (best?.distance ?? .max) {
                        best = (label, distance)
                    }
                }
            }
            if let best { found.append(best) }
        }
        return found.sorted { $0.distance < $1.distance }.prefix(limit).map(\.name)
    }

    static func key(_ text: String) -> String {
        ShortcutMatching.words(text).filter { !ignored.contains($0) }.joined()
    }

    private static let ignored = Set(["app", "apps", "the", "a", "an", "my", "ios", "ipados", "iphone", "ipad"]).union(germanIgnored)
    private static let germanIgnored: Set<String> = ["die", "der", "das", "den", "dem", "des", "meine", "meiner", "meinen", "mein"]

    private static func keys(_ entry: ShortcutCatalogEntry) -> [String] {
        ([entry.name] + entry.allAliases).map(key)
    }
}
