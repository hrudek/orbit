import Foundation

// iOS cannot list installed apps, so a shortcut carries a link or the name of a Shortcuts-app shortcut.
struct AppShortcut: Codable, Hashable, Sendable, Identifiable {
    enum Target: Hashable, Sendable {
        case url(String)
        case shortcut(String)
    }

    static let defaultIcon = "arrow.up.forward.app"

    var id: String
    var name: String
    var icon: String
    var tint: MiniAppColor
    var target: Target
    var catalogID: String?
    var usesOwnIcon: Bool?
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

    var url: URL? {
        switch target {
        case .url(let text): Self.link(text)
        case .shortcut(let name): Self.runShortcutURL(name)
        }
    }

    static func isSymbolName(_ text: String) -> Bool {
        guard let first = text.first, first.isLetter else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == ".") }
    }

    static func validIcon(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if isSymbolName(text) { return text }
        guard text.count == 1, let scalar = text.unicodeScalars.first, scalar.properties.isEmoji, scalar.value > 0x7F else {
            return nil
        }
        return text
    }

    static func runShortcutURL(_ name: String) -> URL? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/")
        guard let escaped = name.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "shortcuts://run-shortcut?name=\(escaped)")
    }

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

    var scheme: String? {
        url?.scheme?.lowercased()
    }

    static func isScheme(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first, CharacterSet.letters.contains(first), first.isASCII else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-.")
        return text.unicodeScalars.allSatisfy(allowed.contains)
    }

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

extension AppShortcut {
    var openFailure: String {
        switch target {
        case .url(let link):
            "“\(name)” didn’t open. The app may not be installed, or its link (\(link)) is wrong. Change it with Edit Shortcut in the Library."
        case .shortcut(let shortcut):
            "Shortcuts couldn’t run “\(shortcut)”. In the Shortcuts app, create a shortcut with that name and the “Open App” action."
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

    var miniApp: MiniAppManifest? {
        if case .miniApp(let app) = self { app } else { nil }
    }

    var name: String {
        switch self {
        case .miniApp(let app): app.name
        case .shortcut(let shortcut): shortcut.name
        }
    }

    var icon: String {
        switch self {
        case .miniApp(let app): app.symbol
        case .shortcut(let shortcut): shortcut.icon
        }
    }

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

    static func all(miniApps: [MiniAppManifest], shortcuts: [AppShortcut]) -> [LauncherApp] {
        (miniApps.map(LauncherApp.miniApp) + shortcuts.map(LauncherApp.shortcut))
            .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    var isWidgetOnly: Bool {
        if case .miniApp(let app) = self { return app.isWidgetOnly }
        return false
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty || name.localizedStandardContains(query) { return true }
        if case .miniApp(let manifest) = self { return manifest.summary?.localizedStandardContains(query) ?? false }
        return false
    }
}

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
