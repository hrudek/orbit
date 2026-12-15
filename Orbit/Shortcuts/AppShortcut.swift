import Foundation

/// A shortcut on Orbit's launcher that opens another installed app. iOS cannot list installed apps, so a shortcut
/// carries what opens the app: a link (a URL scheme such as `spotify://` or a universal link), or the name of a
/// shortcut in the Shortcuts app, which works for any app (its one "Open App" action is set up once).
struct AppShortcut: Codable, Hashable, Sendable, Identifiable {
    enum Target: Hashable, Sendable {
        /// A URL scheme (`t3code://`, `spotify://`, `mailto:`) or a universal link (`https://…`).
        case url(String)
        /// A shortcut in the Shortcuts app, run by name through `shortcuts://run-shortcut`.
        case shortcut(String)
    }

    /// What a new shortcut shows when nothing else fits.
    static let defaultIcon = "arrow.up.forward.app"

    var id: String
    var name: String
    /// An SF Symbol name or one emoji.
    var icon: String
    var tint: MiniAppColor
    var target: Target
    /// The catalog entry it was made from, if any.
    var catalogID: String?
    /// true: `icon` shows even where the App Store icon is known (the user chose it).
    var usesOwnIcon: Bool?
    /// The App Store app the person chose from a search, for its icon. It stays when the link changes.
    var appStoreID: Int?

    init(id: String, name: String, icon: String = AppShortcut.defaultIcon, tint: MiniAppColor = .named(.blue),
         target: Target, catalogID: String? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
        self.tint = tint
        self.target = target
        self.catalogID = catalogID
    }

    /// What `openURL` opens: the link, or the Shortcuts app running the named shortcut.
    var url: URL? {
        switch target {
        case .url(let text): Self.link(text)
        case .shortcut(let name): Self.runShortcutURL(name)
        }
    }

    /// The icon is an emoji rather than an SF Symbol name.
    var iconIsEmoji: Bool { !Self.isSymbolName(icon) }

    /// SF Symbol names are lowercase ASCII words joined by dots ("arrow.up.forward.app").
    static func isSymbolName(_ text: String) -> Bool {
        guard let first = text.first, first.isLetter else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == ".") }
    }

    /// A usable icon: a symbol name, or exactly one emoji. Anything else is nil.
    static func validIcon(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if isSymbolName(text) { return text }
        guard text.count == 1, let scalar = text.unicodeScalars.first, scalar.properties.isEmoji, scalar.value > 0x7F else {
            return nil
        }
        return text
    }

    /// `shortcuts://run-shortcut?name=…`, with the name fully escaped ("&" and "+" too).
    static func runShortcutURL(_ name: String) -> URL? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/")
        guard let escaped = name.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "shortcuts://run-shortcut?name=\(escaped)")
    }

    /// A link as typed: `spotify://`, `spotify:`, `mailto:a@b.c`, `https://example.com`, or a bare `example.com`
    /// (becomes https). A bare word becomes a scheme (`spotify` opens `spotify://`).
    static func link(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if let colon = text.firstIndex(of: ":") {
            let scheme = String(text[..<colon])
            guard isScheme(scheme) else { return nil }
            let rest = text[text.index(after: colon)...]
            return URL(string: rest.isEmpty ? "\(scheme)://" : text)
        }
        if text.contains("."), !text.hasPrefix("."), !text.hasSuffix(".") {
            return URL(string: "https://\(text)")
        }
        return isScheme(text) ? URL(string: "\(text.lowercased())://") : nil
    }

    /// The link's scheme, lowercased (`canOpenURL` only answers for schemes in `LSApplicationQueriesSchemes`).
    var scheme: String? {
        url?.scheme?.lowercased()
    }

    static func isScheme(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first, CharacterSet.letters.contains(first), first.isASCII else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-.")
        return text.unicodeScalars.allSatisfy(allowed.contains)
    }

    /// A stable id from the name, unique among `existing`: "T3 Code" is `t3-code`, a second one `t3-code-2`.
    static func makeID(name: String, existing: Set<String>) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        var slug = String(folded.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : "-" })
        while slug.contains("--") { slug = slug.replacingOccurrences(of: "--", with: "-") }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if slug.isEmpty { slug = "shortcut" }
        slug = String(slug.prefix(48))
        var id = slug
        var number = 2
        while existing.contains(id) {
            id = "\(slug)-\(number)"
            number += 1
        }
        return id
    }
}

extension AppShortcut.Target: Codable {
    private enum CodingKeys: String, CodingKey {
        case url, shortcut
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let url = try container.decodeIfPresent(String.self, forKey: .url) {
            self = .url(url)
        } else if let name = try container.decodeIfPresent(String.self, forKey: .shortcut) {
            self = .shortcut(name)
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No url or shortcut"))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .url(let url): try container.encode(url, forKey: .url)
        case .shortcut(let name): try container.encode(name, forKey: .shortcut)
        }
    }
}

enum ShortcutBadge: Sendable {
    case appleShortcut, link

    var symbol: String {
        switch self {
        case .appleShortcut: "square.stack.3d.up.fill"
        case .link: "arrow.up.forward"
        }
    }

    var spokenKind: String {
        switch self {
        case .appleShortcut: "Apple Shortcut"
        case .link: "app shortcut"
        }
    }
}

extension AppShortcut.Target {
    var badge: ShortcutBadge {
        switch self {
        case .url: .link
        case .shortcut: .appleShortcut
        }
    }
}

/// One item on the launcher: a mini-app or a shortcut. The Apps grid, the dock, the arc and the sidebar show these.
enum LauncherApp: Identifiable, Hashable, Sendable {
    case miniApp(MiniAppManifest)
    case shortcut(AppShortcut)

    var ref: PinRef {
        switch self {
        case .miniApp(let app): .miniApp(app.id)
        case .shortcut(let shortcut): .shortcut(shortcut.id)
        }
    }

    var id: String { ref.description }

    var name: String {
        switch self {
        case .miniApp(let app): app.name
        case .shortcut(let shortcut): shortcut.name
        }
    }

    /// An SF Symbol name, or an emoji for a shortcut.
    var icon: String {
        switch self {
        case .miniApp(let app): app.symbol
        case .shortcut(let shortcut): shortcut.icon
        }
    }

    /// The App Store app's or website's icon a shortcut shows instead of `icon`.
    var artwork: Artwork? {
        if case .shortcut(let shortcut) = self { return shortcut.artwork }
        return nil
    }

    var badge: ShortcutBadge? {
        if case .shortcut(let shortcut) = self { return shortcut.target.badge }
        return nil
    }

    var accessibilityName: String {
        guard let badge else { return name }
        return "\(name), \(badge.spokenKind)"
    }

    var tint: MiniAppColor {
        switch self {
        case .miniApp(let app): app.tint
        case .shortcut(let shortcut): shortcut.tint
        }
    }

    /// Mini-apps open as a window in Orbit; shortcuts leave Orbit.
    var destination: OrbitDestination? {
        if case .miniApp(let app) = self { return .miniApp(app.id) }
        return nil
    }

    /// Every app for the Apps grid, mini-apps and shortcuts together, by name.
    static func all(miniApps: [MiniAppManifest], shortcuts: [AppShortcut]) -> [LauncherApp] {
        (miniApps.map(LauncherApp.miniApp) + shortcuts.map(LauncherApp.shortcut))
            .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    /// A mini-app with only widgets: the Apps screen lists it under Widgets.
    var isWidgetOnly: Bool {
        if case .miniApp(let app) = self { return app.isWidgetOnly }
        return false
    }

    /// Whether the search text finds this app: its name, or a mini-app's summary. Empty text finds every app.
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty || name.localizedStandardContains(query) { return true }
        if case .miniApp(let manifest) = self { return manifest.summary?.localizedStandardContains(query) ?? false }
        return false
    }
}

/// The Apps screen's two sections: apps and shortcuts, and widget-only items, each filtered by the search text.
struct LauncherSections: Equatable, Sendable {
    var apps: [LauncherApp]
    var widgets: [LauncherApp]

    init(_ all: [LauncherApp], query: String = "") {
        let matches = all.filter { $0.matches(query) }
        apps = matches.filter { !$0.isWidgetOnly }
        widgets = matches.filter(\.isWidgetOnly)
    }

    var all: [LauncherApp] { apps + widgets }
}

extension AppPins {
    /// The pinned apps that exist, mini-apps and shortcuts, in pin order.
    func apps(_ place: PinPlace, miniApps: [MiniAppManifest], shortcuts: [AppShortcut]) -> [LauncherApp] {
        let apps = Dictionary(miniApps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let links = Dictionary(shortcuts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids(place).compactMap { ref in
            switch ref.kind {
            case .miniApp: apps[ref.id].flatMap { $0.isWidgetOnly ? nil : LauncherApp.miniApp($0) }
            case .shortcut: links[ref.id].map(LauncherApp.shortcut)
            }
        }
    }
}
