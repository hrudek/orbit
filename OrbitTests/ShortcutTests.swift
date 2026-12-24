import Foundation
import Testing

private let spotify = AppShortcut(id: "spotify", name: "Spotify", icon: "music.note", tint: .named(.green),
                                  target: .url("spotify://"), catalogID: "spotify")

@Suite("Shortcuts")
struct AppShortcutTests {
    @Test func pinRefRoundTrips() throws {
        let ref = PinRef.shortcut("t3-code")
        #expect(ref.description == "shortcut:t3-code")
        #expect(PinRef("shortcut:t3-code") == ref)
        let pins = AppPins(dock: [.miniApp("steps"), .shortcut("t3-code")], sidebar: [.shortcut("spotify")])
        let decoded = try JSONDecoder().decode(AppPins.self, from: JSONEncoder().encode(pins))
        #expect(decoded == pins)
        let text = String(decoding: try JSONEncoder().encode(pins), as: UTF8.self)
        #expect(text.contains("\"shortcut:t3-code\""))
    }

    @Test func shortcutsCarryABadgeByTarget() throws {
        let halide = AppShortcut(id: "h", name: "Halide", target: .shortcut("Halide"))
        #expect(LauncherApp.shortcut(spotify).badge == .link)
        #expect(LauncherApp.shortcut(halide).badge == .appleShortcut)
        #expect(LauncherApp.miniApp(try Fixtures.stepsManifest()).badge == nil)
        #expect(LauncherApp.shortcut(spotify).accessibilityName == "Spotify, app shortcut")
        #expect(LauncherApp.shortcut(halide).accessibilityName == "Halide, Apple Shortcut")
    }

    @Test func urls() {
        #expect(spotify.url?.absoluteString == "spotify://")
        #expect(AppShortcut.link("spotify:")?.absoluteString == "spotify://")
        #expect(AppShortcut.link("spotify")?.absoluteString == "spotify://")
        #expect(AppShortcut.link("mailto:me@example.com")?.absoluteString == "mailto:me@example.com")
        #expect(AppShortcut.link("github.com")?.absoluteString == "https://github.com")
        #expect(AppShortcut.link("https://t3.codes/x")?.scheme == "https")
        #expect(AppShortcut.link("not a link") == nil)
        #expect(AppShortcut.link("1x://") == nil)
        let run = AppShortcut(id: "a", name: "A", target: .shortcut("Open T3 & Co"))
        #expect(run.url?.absoluteString == "shortcuts://run-shortcut?name=Open%20T3%20%26%20Co")
        #expect(run.scheme == "shortcuts")
    }

    @Test func icons() {
        #expect(AppShortcut.validIcon("music.note") == "music.note")
        #expect(AppShortcut.validIcon("🎧") == "🎧")
        #expect(AppShortcut.isSymbolName("music.note") && !AppShortcut.isSymbolName("🎧"))
        #expect(AppShortcut.validIcon("Music Note") == nil)
        #expect(AppShortcut.validIcon("🎧🎧") == nil)
    }

    @Test func ids() {
        #expect(AppShortcut.makeID(name: "T3 Code", existing: []) == "t3-code")
        #expect(AppShortcut.makeID(name: "T3 Code", existing: ["t3-code"]) == "t3-code-2")
        #expect(AppShortcut.makeID(name: "Bücher!", existing: []) == "bucher")
        #expect(AppShortcut.makeID(name: "🎧", existing: []) == "shortcut")
    }
}

@Suite("Shortcut store")
struct ShortcutStoreTests {
    private func store() -> ShortcutStore {
        ShortcutStore(file: FileManager.default.temporaryDirectory
            .appending(path: "orbit-shortcuts-\(UUID().uuidString)/Shortcuts.json"))
    }

    @Test func savesReplacesAndDeletes() throws {
        let store = store()
        #expect(store.all().isEmpty)
        let t3 = AppShortcut(id: "t3-code", name: "T3 Code", target: .url("t3code://"), catalogID: "t3-code")
        let run = AppShortcut(id: "bank", name: "Bank", icon: "🏦", tint: .hex(0x112233), target: .shortcut("Open Bank"))
        try store.save(t3)
        try store.save(run)
        #expect(store.all() == [run, t3])
        var renamed = t3
        renamed.name = "Code"
        try store.save(renamed)
        #expect(store.all().map(\.name) == ["Bank", "Code"])
        #expect(store.shortcut(id: "bank")?.target == .shortcut("Open Bank"))
        try store.delete(id: "bank")
        #expect(store.all() == [renamed])
    }

    @Test func skipsEntriesItCannotRead() throws {
        let store = store()
        try FileManager.default.createDirectory(at: store.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("""
        {"formatVersion": 1, "shortcuts": [
          {"id": "a", "name": "A", "icon": "star", "tint": "blue", "target": {"url": "a://"}},
          {"id": "b", "name": "B", "icon": "star", "tint": "blue", "target": {"future": "x"}}
        ]}
        """.utf8).write(to: store.file)
        #expect(store.all().map(\.id) == ["a"])
    }
}

@Suite("Shortcut catalog")
struct ShortcutCatalogTests {
    @Test func findsAppsByNameAliasAndLink() {
        #expect(ShortcutCatalog.entry(exactly: "iOS-Files-App")?.id == "files")
        #expect(ShortcutCatalog.entry(exactly: "Dateien")?.id == "files")
        #expect(ShortcutCatalog.entry(exactly: "Twitter")?.id == "x")
        #expect(ShortcutCatalog.entry(exactly: "Acme Bank") == nil)
        #expect(ShortcutCatalog.entry(for: URL(string: "spotify://album")!)?.id == "spotify")
        #expect(ShortcutCatalog.search("spo").map(\.id) == ["spotify"])
    }

    @Test func entriesAreValid() {
        #expect(Set(ShortcutCatalog.entries.map(\.id)).count == ShortcutCatalog.entries.count)
        for entry in ShortcutCatalog.entries {
            #expect(AppShortcut.link(entry.url) != nil, "\(entry.id)")
            #expect(AppShortcut.isSymbolName(entry.symbol), "\(entry.id)")
        }
    }

    @Test func queriesSchemesMatchTheCatalog() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appending(path: "project.yml"), encoding: .utf8)
        let lines = project.components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "LSApplicationQueriesSchemes:" })
        let listed = lines[(start + 1)...].prefix { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }
            .map { $0.trimmingCharacters(in: .whitespaces).dropFirst(2).trimmingCharacters(in: .init(charactersIn: "\"' ")) }
        #expect(listed == ShortcutCatalog.querySchemes)
        #expect(listed.count <= ShortcutCatalog.maxQuerySchemes)
        #expect(listed.contains("shortcuts"))
    }
}

@Suite("App Store icons")
struct AppStoreIconTests {
    @Test func lookupURL() {
        #expect(AppStoreIcon.lookupURL(id: 324684580, country: "DE")?.absoluteString
            == "https://itunes.apple.com/lookup?country=de&id=324684580")
        #expect(AppStoreIcon.lookupURL(id: 324684580, country: "")?.absoluteString
            == "https://itunes.apple.com/lookup?country=us&id=324684580")
        #expect(AppStoreIcon.storefront("419") == "us")
    }

    @Test func readsResults() throws {
        let apps = try AppStoreIcon.apps(from: Data("""
        {"resultCount": 2, "results": [
          {"trackId": 6787819824, "artworkUrl100": "https://a/100.jpg", "artworkUrl512": "https://a/512.jpg"},
          {"trackId": 1, "artworkUrl100": "https://a/old.jpg"}
        ]}
        """.utf8))
        #expect(apps.map(\.trackId) == [6787819824, 1])
        #expect(apps[0].artworkURL?.absoluteString == "https://a/512.jpg")
        #expect(apps[1].artworkURL?.absoluteString == "https://a/old.jpg")
    }

    @Test func oldShortcutsStillLoadAndNewFieldsRoundTrip() throws {
        let old = try JSONDecoder().decode(AppShortcut.self, from: Data("""
        {"id": "a", "name": "A", "icon": "star", "tint": "blue", "target": {"url": "a://"}}
        """.utf8))
        #expect(old.usesOwnIcon == nil && old.showsAppIcon)
        #expect(!String(decoding: try JSONEncoder().encode(old), as: UTF8.self).contains("usesOwnIcon"))
        var own = spotify
        own.usesOwnIcon = true
        #expect(try JSONDecoder().decode(AppShortcut.self, from: JSONEncoder().encode(own)) == own)
    }

    @Test func whichIconShows() {
        #expect(spotify.appIconID == 324684580)
        #expect(LauncherApp.shortcut(spotify).artwork == .appStore(324684580))
        var own = spotify
        own.usesOwnIcon = true
        #expect(own.appIconID == nil)
        #expect(AppShortcut(id: "w", name: "Wallet", target: .shortcut("Wallet")).appIconID == 1160481993)
        #expect(AppShortcut(id: "m", name: "My Music", target: .url("music://")).appIconID == 1108187390)
        let others = [("Mail", "protonmail://"), ("Calendar", "x-fantastical3://"), ("Music", "deezer://"), ("Notes", "bear://"),
                      ("Maps", "https://www.google.com/maps"), ("Overcast", "overcast://")]
        for (name, link) in others {
            #expect(AppShortcut(id: "x", name: name, target: .url(link)).appIconID == nil, "\(name)")
        }
        #expect(AppShortcut(id: "i", name: "Ivory", target: .shortcut("Ivory")).appIconID == nil)
        #expect(AppShortcut(id: "app-store", name: "App Store", icon: "bag", tint: .named(.blue), target: .url("itms-apps://"), catalogID: "app-store").appIconID == nil)
    }

    @Test func catalogIDsAreUnique() {
        let ids = ShortcutCatalog.entries.compactMap(\.appStoreID)
        #expect(Set(ids).count == ids.count)
        #expect(ShortcutCatalog.entry(id: "t3-code")?.appStoreID == 6787819824)
    }
}

@Suite("Choosing an App Store icon")
struct AppIconChoiceTests {
    private let halide = AppStoreIcon.App(trackId: 885697368, trackName: "Halide Mark III - Pro Camera",
                                          sellerName: "Lux Optics Incorporated", artworkUrl100: "https://a/halide.jpg")
    private let blackmagic = AppStoreIcon.App(trackId: 6449580241, trackName: "Blackmagic Camera",
                                              artistName: "Blackmagic Design Inc")
    private let camera = AppShortcut(id: "halide", name: "Halide", target: .url("halide://"))

    @Test func searchURL() {
        #expect(AppStoreIcon.searchURL(query: " Halide & Co ", country: "DE")?.absoluteString
            == "https://itunes.apple.com/search?country=de&entity=software&limit=5&term=Halide%20%26%20Co")
        #expect(AppStoreIcon.searchURL(query: "  ", country: "de") == nil)
    }

    @Test func readsSearchResults() throws {
        let apps = try AppStoreIcon.apps(from: Data("""
        {"resultCount": 2, "results": [
          {"trackId": 885697368, "trackName": "Halide Mark III - Pro Camera", "sellerName": "Lux Optics Incorporated",
           "artistName": "Lux Optics Incorporated", "artworkUrl100": "https://a/100.jpg", "artworkUrl512": "https://a/512.jpg"},
          {"trackId": 694647259, "trackName": "ProCamera. Professional Camera", "artistName": "Cocologics"}
        ]}
        """.utf8))
        #expect(apps.map(\.name) == ["Halide Mark III - Pro Camera", "ProCamera. Professional Camera"])
        #expect(apps.map(\.developer) == ["Lux Optics Incorporated", "Cocologics"])
        #expect(apps[0].thumbnailURL?.absoluteString == "https://a/100.jpg")
        #expect(apps[1].thumbnailURL == nil)
    }

    @Test func aChosenIconComesFirstAndAnOwnIconWins() throws {
        let old = try JSONDecoder().decode(AppShortcut.self, from: Data("""
        {"id": "a", "name": "A", "icon": "star", "tint": "blue", "target": {"url": "spotify://"}, "usesOwnIcon": true}
        """.utf8))
        #expect(old.appStoreID == nil && old.appIconID == nil)
        var chosen = spotify
        chosen.appStoreID = 42
        #expect(chosen.appIconID == 42)
        #expect(try JSONDecoder().decode(AppShortcut.self, from: JSONEncoder().encode(chosen)) == chosen)
        chosen.target = .url("deezer://")
        #expect(chosen.appIconID == 42)
        chosen.usesOwnIcon = true
        #expect(chosen.appIconID == nil)
    }

}

@Suite("Website icons")
struct WebIconTests {
    private let page = URL(string: "https://www.example.com/docs/start")!

    @Test func readsIconLinks() {
        let html = """
        <html><head>
        <link rel="stylesheet" href="/site.css">
        <LINK REL="icon" type="image/png" sizes="16x16 32x32" href="/favicon-32.png">
        <link rel=icon sizes=192x192 href=icons/android.png>
        <link rel="apple-touch-icon" sizes="152x152" href="https://example.com/touch-152.png">
        <link href='/touch-180.png?v=2&amp;x=1' rel='apple-touch-icon' sizes='180x180' />
        <link rel="icon" type="image/svg+xml" href="/logo.svg">
        <link rel="mask-icon" href="/pinned.svg">
        <linkage rel="icon" href="/no.png">
        </head></html>
        """
        let links = WebIcon.links(in: html, base: page)
        #expect(links == [
            WebIcon.Link(url: URL(string: "https://www.example.com/favicon-32.png")!, touch: false, size: 32),
            WebIcon.Link(url: URL(string: "https://www.example.com/docs/icons/android.png")!, touch: false, size: 192),
            WebIcon.Link(url: URL(string: "https://example.com/touch-152.png")!, touch: true, size: 152),
            WebIcon.Link(url: URL(string: "https://www.example.com/touch-180.png?v=2&x=1")!, touch: true, size: 180),
        ])
    }

    @Test func resolvesAgainstTheBaseTag() {
        let html = #"<base href="https://www.example.com/static/"><link rel="apple-touch-icon" href="touch.png">"#
        #expect(WebIcon.links(in: html, base: page).map(\.url.absoluteString) == ["https://www.example.com/static/touch.png"])
        let relative = #"<link rel="shortcut icon" href="//cdn.example.com/f.ico">"#
        #expect(WebIcon.links(in: relative, base: page).map(\.url.absoluteString) == ["https://cdn.example.com/f.ico"])
    }

    @Test func prefersLargeTouchIconsThenTheDefaultThenBigIcons() {
        let links = [
            WebIcon.Link(url: URL(string: "https://www.example.com/favicon-32.png")!, touch: false, size: 32),
            WebIcon.Link(url: URL(string: "https://www.example.com/icon-96.png")!, touch: false, size: 96),
            WebIcon.Link(url: URL(string: "https://www.example.com/favicon.ico")!, touch: false, size: nil),
            WebIcon.Link(url: URL(string: "https://www.example.com/icon-192.png")!, touch: false, size: 192),
            WebIcon.Link(url: URL(string: "https://www.example.com/touch-120.png")!, touch: true, size: 120),
            WebIcon.Link(url: URL(string: "https://www.example.com/touch.png")!, touch: true, size: nil),
            WebIcon.Link(url: URL(string: "https://tracker.other.net/touch-512.png")!, touch: true, size: 512),
        ]
        #expect(WebIcon.candidates(links, page: page).map(\.absoluteString) == [
            "https://www.example.com/touch.png",
            "https://www.example.com/touch-120.png",
            "https://www.example.com/apple-touch-icon.png",
            "https://www.example.com/icon-192.png",
            "https://www.example.com/icon-96.png",
            "https://www.example.com/favicon.ico",
        ])
        #expect(WebIcon.candidates([], page: page).map(\.absoluteString) == ["https://www.example.com/apple-touch-icon.png"])
    }

    @Test func sitesAndSizes() {
        let site = URL(string: "https://github.com/hrudek")!
        #expect(WebIcon.host(of: URL(string: "https://WWW.GitHub.com/x")!) == "github.com")
        #expect(WebIcon.host(of: URL(string: "spotify://album")!) == nil)
        #expect(WebIcon.sameSite(URL(string: "https://www.github.com/favicon.ico")!, site))
        #expect(WebIcon.sameSite(URL(string: "https://gist.github.com/a.png")!, site))
        #expect(!WebIcon.sameSite(URL(string: "https://github.githubassets.com/favicon.svg")!, site))
        #expect(!WebIcon.sameSite(URL(string: "https://notgithub.com/a.png")!, site))
        #expect(!WebIcon.sameSite(URL(string: "https://github.io/a.png")!, URL(string: "https://someone.github.io")!))
        #expect(!WebIcon.sameSite(URL(string: "https://example.com/a.png")!, URL(string: "https://m.example.com")!))
        #expect(WebIcon.endsHead(Data("<title>x</title></HEAD>".utf8)))
        #expect(!WebIcon.endsHead(Data("<head>".utf8)))
        #expect(WebIcon.largestSize("16x16 32x32") == 32)
        #expect(WebIcon.largestSize("any") == nil)
        #expect(WebIcon.largestSize(nil) == nil)
    }

    @Test func whichShortcutsShowASiteIcon() {
        let docs = AppShortcut(id: "d", name: "Docs", target: .url("https://www.example.com/docs"))
        #expect(docs.artwork == .website("example.com"))
        #expect(AppShortcut(id: "b", name: "Bare", target: .url("example.com")).artwork == .website("example.com"))
        var own = docs
        own.usesOwnIcon = true
        #expect(own.artwork == nil)
        var chosen = docs
        chosen.appStoreID = 42
        #expect(chosen.artwork == .appStore(42))
        #expect(spotify.artwork == .appStore(324684580))
        #expect(AppShortcut(id: "x", name: "X", target: .url("deezer://")).artwork == nil)
        #expect(AppShortcut(id: "h", name: "Halide", target: .shortcut("Halide")).artwork == nil)
    }
}
