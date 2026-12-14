import Foundation
import Testing

private let spotify = AppShortcut(id: "spotify", name: "Spotify", icon: "music.note", tint: .named(.green),
                                  target: .url("spotify://"), catalogID: "spotify")
private let sleepApp = MiniAppRef(id: "sleep", name: "Sleep")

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

    @Test func pinnedAppsMixMiniAppsAndShortcutsInPinOrder() throws {
        let steps = try Fixtures.stepsManifest()
        let pins = AppPins(dock: [.shortcut("spotify"), .miniApp(steps.id), .shortcut("gone")])
        let apps = pins.apps(.dock, miniApps: [steps], shortcuts: [spotify])
        #expect(apps.map(\.ref) == [.shortcut("spotify"), .miniApp(steps.id)])
        #expect(apps.first?.name == "Spotify")
        #expect(apps.first?.destination == nil)
        #expect(apps.last?.destination == .miniApp(steps.id))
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
        #expect(AppShortcut.validIcon("Music Note") == nil)
        #expect(AppShortcut.validIcon("🎧🎧") == nil)
        #expect(AppShortcut(id: "a", name: "A", icon: "🎧", target: .url("x://")).iconIsEmoji)
        #expect(!spotify.iconIsEmoji)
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
        let run = AppShortcut(id: "bank", name: "Bank", icon: "🏦", tint: .hex(0x112233), target: .shortcut("Bank öffnen"))
        try store.save(t3)
        try store.save(run)
        #expect(store.all() == [run, t3])
        var renamed = t3
        renamed.name = "Code"
        try store.save(renamed)
        #expect(store.all().map(\.name) == ["Bank", "Code"])
        #expect(store.shortcut(id: "bank")?.target == .shortcut("Bank öffnen"))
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
    @Test func findsAppsByNameAliasAndTypo() {
        #expect(ShortcutCatalog.entry(named: "T3 Code")?.url == "t3code://")
        #expect(ShortcutCatalog.entry(named: "der T3 Code-App")?.id == "t3-code")
        #expect(ShortcutCatalog.entry(named: "t3code")?.id == "t3-code")
        #expect(ShortcutCatalog.entry(named: "spotify")?.id == "spotify")
        #expect(ShortcutCatalog.entry(named: "Spotfy")?.id == "spotify")
        #expect(ShortcutCatalog.entry(named: "Kalender")?.id == "calendar")
        #expect(ShortcutCatalog.entry(named: "Twitter")?.id == "x")
        #expect(ShortcutCatalog.entry(named: "App Store")?.id == "app-store")
        #expect(ShortcutCatalog.entry(named: "Meine Bank") == nil)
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

    /// `canOpenURL` only answers for schemes in `LSApplicationQueriesSchemes`, which holds at most 50.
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

@Suite("Shortcut routing")
struct ShortcutRoutingTests {
    private func command(_ prompt: String, shortcuts: [MiniAppRef] = []) -> ShortcutCommand? {
        guard case .shortcut(let command) = PromptRouter.intent(of: prompt, apps: [sleepApp], shortcuts: shortcuts) else {
            return nil
        }
        return command
    }

    @Test("Adding a shortcut never builds", arguments: [
        ("füge einen Shortcut zu der T3 Code-App hinzu", "T3 Code", nil),
        ("Füge eine Verknüpfung zu Spotify hinzu", "Spotify", nil),
        ("add a shortcut to Spotify", "Spotify", nil),
        ("Add a Spotify shortcut", "Spotify", nil),
        ("Kannst du bitte einen Shortcut für Google Maps anlegen?", "Google Maps", nil),
        ("erstelle eine Verknüpfung zur Notizen-App", "Notizen", nil),
        ("add a shortcut to Spotify and pin it to the dock", "Spotify", PinPlace.dock),
        ("Füge einen Shortcut zu WhatsApp in der Seitenleiste hinzu", "WhatsApp", PinPlace.sidebar),
    ] as [(String, String, PinPlace?)])
    func adds(_ prompt: String, _ name: String, _ pin: PinPlace?) {
        #expect(command(prompt) == ShortcutCommand(action: .add, name: name, pin: pin))
    }

    @Test func addWithALink() {
        #expect(command("add a shortcut to https://github.com/hrudek") == ShortcutCommand(action: .add, name: "", url: "https://github.com/hrudek"))
        #expect(command("Füge einen Link zu obsidian://open hinzu")?.url == "obsidian://open")
    }

    @Test("Pinning goes to the shortcut path", arguments: [
        ("pin Spotify to the dock", "Spotify", PinPlace.dock),
        ("Pinne Spotify ans Dock", "Spotify", .dock),
        ("add Spotify to the sidebar", "Spotify", .sidebar),
        ("Hefte T3 Code an die Seitenleiste", "T3 Code", .sidebar),
    ] as [(String, String, PinPlace)])
    func pins(_ prompt: String, _ name: String, _ place: PinPlace) {
        #expect(command(prompt) == ShortcutCommand(action: .pin, name: name, pin: place))
    }

    @Test func unpins() {
        #expect(command("unpin Spotify") == ShortcutCommand(action: .unpin, name: "Spotify", pin: .dock))
        #expect(command("entferne Spotify aus der Seitenleiste") == ShortcutCommand(action: .unpin, name: "Spotify", pin: .sidebar))
    }

    @Test("Deleting a shortcut is not deleting a mini-app", arguments: [
        ("lösche den Shortcut T3 Code", "T3 Code"),
        ("Lösche die Verknüpfung Spotify", "Spotify"),
        ("delete the Spotify shortcut", "Spotify"),
        ("den Spotify-Shortcut löschen", "Spotify"),
        ("Remove the shortcut to Sleep", "Sleep"),
    ])
    func deletes(_ prompt: String, _ name: String) {
        #expect(command(prompt) == ShortcutCommand(action: .delete, name: name))
    }

    @Test func storedShortcutsAreFoundWithoutTheWord() {
        let stored = [MiniAppRef(id: "spotify", name: "Spotify")]
        #expect(command("delete Spotify", shortcuts: stored) == ShortcutCommand(action: .delete, name: "Spotify"))
        #expect(command("öffne Spotify", shortcuts: stored) == ShortcutCommand(action: .open, name: "Spotify"))
        // A mini-app with the name still wins.
        #expect(PromptRouter.intent(of: "delete Sleep", apps: [sleepApp], shortcuts: [MiniAppRef(id: "sleep-x", name: "Sleep")])
            == .manage(.delete, .one(sleepApp)))
    }

    @Test("Questions and negations stay with the chat", arguments: [
        "how do I add a shortcut?",
        "Wie füge ich eine Verknüpfung hinzu?",
        "what shortcuts do I have?",
        "don't add a shortcut to Spotify",
        "Füge keinen Shortcut hinzu",
    ])
    func answers(_ prompt: String) {
        #expect(PromptRouter.intent(of: prompt, apps: [sleepApp]) == .answer)
    }
}

@Suite("Shortcut plans")
struct ShortcutPlannerTests {
    @Test func addUsesTheCatalogElseTheShortcutsApp() throws {
        guard case .add(let t3, nil) = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "T3 Code"), shortcuts: [], miniApps: []) else {
            Issue.record("no add"); return
        }
        #expect(t3.target == .url("t3code://"))
        #expect(t3.id == "t3-code")
        #expect(t3.catalogID == "t3-code")
        guard case .add(let bank, .dock) = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "meine bank", pin: .dock),
                                                                shortcuts: [], miniApps: []) else {
            Issue.record("no add"); return
        }
        #expect(bank.name == "Meine Bank")
        #expect(bank.target == .shortcut("Meine Bank"))
        #expect(ShortcutReplies.added(bank, pinned: .dock, german: true).contains("Kurzbefehl „Meine Bank“"))
    }

    @Test func addTwiceKeepsOne() {
        #expect(ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "spotify"), shortcuts: [spotify], miniApps: [])
            == .exists(spotify, pin: nil))
    }

    @Test func linkIconAndColor() {
        let command = ShortcutCommand(action: .add, name: "", url: "spotify://album", icon: "🎧", color: "pink")
        guard case .add(let shortcut, _) = ShortcutPlanner.plan(command, shortcuts: [], miniApps: []) else {
            Issue.record("no add"); return
        }
        #expect(shortcut.name == "Spotify")
        #expect(shortcut.icon == "🎧")
        #expect(shortcut.tint == .named(.pink))
        #expect(ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "x", url: "no link"), shortcuts: [], miniApps: [])
            == .badLink("no link"))
    }

    @Test func editDeletePin() {
        let edit = ShortcutCommand(action: .edit, name: "Spotify", newName: "Musik", color: "#FF0000")
        guard case .update(let changed) = ShortcutPlanner.plan(edit, shortcuts: [spotify], miniApps: []) else {
            Issue.record("no update"); return
        }
        #expect(changed.id == "spotify" && changed.name == "Musik" && changed.tint == .hex(0xFF0000))
        #expect(ShortcutPlanner.plan(ShortcutCommand(action: .delete, name: "spotify"), shortcuts: [spotify], miniApps: [])
            == .confirmDelete(spotify))
        #expect(ShortcutPlanner.plan(ShortcutCommand(action: .delete, name: "Netflix"), shortcuts: [spotify], miniApps: [])
            == .notFound("Netflix"))
        #expect(ShortcutPlanner.plan(ShortcutCommand(action: .pin, name: "Sleep", pin: .sidebar), shortcuts: [], miniApps: [sleepApp])
            == .pin(.miniApp("sleep"), name: "Sleep", .sidebar))
        guard case .add(let added, .dock) = ShortcutPlanner.plan(ShortcutCommand(action: .pin, name: "Netflix", pin: .dock),
                                                                 shortcuts: [], miniApps: []) else {
            Issue.record("no add"); return
        }
        #expect(added.target == .url("nflx://"))
    }
}

@MainActor
@Suite("Shortcuts in the chat")
struct ShortcutChatTests {
    final class Recorder {
        var shortcuts: [AppShortcut] = []
        var pins = AppPins()
        var opened: [AppShortcut] = []
        var built = 0
        var deletedMiniApps: [MiniAppRef] = []
    }

    private let data = FakeChatData(context: DataContext(snapshot: DataSnapshot(points: [:]), locale: Locale(identifier: "en_US")))

    private func session(_ engine: any ChatEngine, _ recorder: Recorder) -> ChatSession {
        let session = ChatSession(apps: { [sleepApp] }, shortcuts: { recorder.shortcuts }, synced: { false }) { engine }
        session.actions = ChatActions(
            build: { _, _ in recorder.built += 1 },
            delete: { recorder.deletedMiniApps.append($0) },
            saveShortcut: { shortcut, _ in
                recorder.shortcuts.removeAll { $0.id == shortcut.id }
                recorder.shortcuts.append(shortcut)
            },
            deleteShortcut: { shortcut in
                recorder.shortcuts.removeAll { $0.id == shortcut.id }
                recorder.pins.remove(.shortcut(shortcut.id))
            },
            openShortcut: { recorder.opened.append($0) },
            setPin: { ref, place, on in
                if on { try recorder.pins.pin(ref, to: place) } else { recorder.pins.unpin(ref, from: place) }
            })
        return session
    }

    @Test func typedAddRunsWithoutTheModelOrConfirmation() {
        let recorder = Recorder()
        let model = ScriptedChatModel([])
        let chat = session(ToolChatEngine(model: model, data: data), recorder)
        #expect(chat.send("füge einen Shortcut zu der T3 Code-App hinzu") == nil)
        #expect(model.requests.isEmpty)
        #expect(recorder.built == 0)
        #expect(recorder.shortcuts.map(\.target) == [.url("t3code://")])
        #expect(chat.messages.last?.text == "„T3 Code“ ist jetzt in deinen Apps.")
        #expect(chat.messages.last?.card == nil)
        chat.send("pin Spotify to the dock")
        #expect(recorder.pins.dock == [.shortcut("spotify")])
    }

    @Test func modelAddsAndPins() async {
        let recorder = Recorder()
        let model = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "s", name: "manage_shortcut", arguments: [
            "action": "add", "name": "Spotify", "pin": "sidebar",
        ])])])
        let chat = session(ToolChatEngine(model: model, data: data), recorder)
        await chat.send("I'd like to get to Spotify from Orbit's sidebar")?.value
        #expect(recorder.shortcuts.map(\.id) == ["spotify"])
        #expect(recorder.pins.sidebar == [.shortcut("spotify")])
        #expect(chat.messages.last?.text == "Added “Spotify” to your apps and pinned it to the Sidebar.")
        #expect(model.requests.first?.tools.contains { $0.name == "manage_shortcut" } == true)
        #expect(model.requests.first?.system.contains("T3 Code") == true)
    }

    @Test func deleteWaitsForConfirmation() async {
        let recorder = Recorder()
        recorder.shortcuts = [spotify]
        try? recorder.pins.pin(.shortcut("spotify"), to: .dock)
        let model = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "d", name: "manage_shortcut", arguments: [
            "action": "delete", "name": "spotify",
        ])])])
        let chat = session(ToolChatEngine(model: model, data: data), recorder)
        await chat.send("that music shortcut can go")?.value
        let card = chat.messages.last!
        #expect(card.card == .confirmDeleteShortcut(spotify))
        #expect(recorder.shortcuts == [spotify])
        #expect(recorder.deletedMiniApps.isEmpty)
        chat.confirmDelete(in: card)
        #expect(recorder.shortcuts.isEmpty)
        #expect(recorder.pins.dock.isEmpty)
        #expect(chat.messages.last?.text == "“Spotify” deleted.")
        // The card is gone.
        chat.confirmDelete(in: card)
        #expect(chat.messages.last?.text == "“Spotify” deleted.")
    }

    @Test func typedDeleteCanBeCancelled() {
        let recorder = Recorder()
        recorder.shortcuts = [spotify]
        let chat = session(DemoChat.engine(data: data), recorder)
        chat.send("lösche den Shortcut Spotify")
        #expect(chat.messages.last?.card == .confirmDeleteShortcut(spotify))
        #expect(chat.messages.last?.text == "Die Verknüpfung „Spotify“ löschen? Die App selbst bleibt installiert.")
        chat.cancelCard(in: chat.messages.last!)
        #expect(recorder.shortcuts == [spotify])
        #expect(chat.messages.last?.text == "Okay, “Spotify” stays.")
    }

    @Test func badToolInputAsksAgain() async throws {
        let model = ScriptedChatModel([
            ChatModelReply(text: "", calls: [ChatToolCall(id: "x", name: "manage_shortcut", arguments: ["action": "add"])]),
            ChatModelReply(text: "Which app?"),
        ])
        let outcome = try await ToolChatEngine(model: model, data: data).respond(to: "x", context: ChatContext()) { _ in }
        #expect(outcome == .answer(text: "Which app?", readings: []))
    }
}

@Suite("App Store icons")
struct AppStoreIconTests {
    private func app(_ id: Int, _ name: String, _ bundle: String) -> AppStoreIcon.App {
        AppStoreIcon.App(trackId: id, trackName: name, bundleId: bundle, artworkUrl512: "https://example.com/\(id).jpg")
    }

    @Test func urls() throws {
        let search = try #require(AppStoreIcon.searchURL(name: " T3 Code & more ", country: "DE"))
        #expect(search.absoluteString
            == "https://itunes.apple.com/search?country=de&entity=software&limit=10&term=T3%20Code%20%26%20more")
        #expect(AppStoreIcon.searchURL(name: "  ", country: "de") == nil)
        #expect(AppStoreIcon.lookupURL(id: 324684580, country: "")?.absoluteString
            == "https://itunes.apple.com/lookup?country=us&id=324684580")
        #expect(AppStoreIcon.storefront("419") == "us")
    }

    /// The API's answer as it comes, trimmed to the fields Orbit reads.
    @Test func readsResults() throws {
        let apps = try AppStoreIcon.apps(from: Data("""
        {"resultCount": 2, "results": [
          {"trackId": 6787819824, "trackName": "T3 Code - Remote Claude & more", "artworkUrl100": "https://a/100.jpg",
           "artworkUrl512": "https://a/512.jpg", "bundleId": "com.t3tools.t3code"},
          {"trackId": 1, "trackName": "Old", "artworkUrl100": "https://a/old.jpg"}
        ]}
        """.utf8))
        #expect(apps.map(\.trackId) == [6787819824, 1])
        #expect(apps[0].artworkURL?.absoluteString == "https://a/512.jpg")
        #expect(apps[1].artworkURL?.absoluteString == "https://a/old.jpg")
    }

    /// Names, ids and top bundle ids as the API gave them (December 2026); only the top result can match, and only
    /// when the link's scheme names it.
    @Test func matchesOnlyATopResultTheSchemeNames() {
        let overcast = [app(888422857, "Overcast Podcast App", "fm.overcast.overcast"),
                        app(1, "Pocket Casts", "au.com.shiftyjelly.podcasts")]
        #expect(AppStoreIcon.match(overcast, name: "Overcast", scheme: "overcast")?.trackId == 888422857)
        let waze = [app(323229106, "Waze Navigation und Verkehr", "com.waze.iphone")]
        #expect(AppStoreIcon.match(waze, name: "Waze", scheme: "waze")?.trackId == 323229106)
        let komoot = [app(447374873, "komoot - Wandern und Radfahren", "de.komoot.berlinbikeapp")]
        #expect(AppStoreIcon.match(komoot, name: "Komoot", scheme: "komoot")?.trackId == 447374873)
        let perplexity = [app(1668000334, "Perplexity - Fragen Sie etwas", "ai.perplexity.app")]
        #expect(AppStoreIcon.match(perplexity, name: "Perplexity", scheme: "perplexity-app")?.trackId == 1668000334)
        // The name alone is no evidence: the scheme opens another app.
        let wikipedia = [app(324715238, "Wikipedia", "org.wikimedia.wikipedia")]
        #expect(AppStoreIcon.match(wikipedia, name: "Wikipedia", scheme: "wikiwand") == nil)
        #expect(AppStoreIcon.match(overcast, name: "Overcast", scheme: "pktc") == nil)
        let bank = [app(284847138, "Bank of America Mobile Banking", "com.bankofamerica.BofA")]
        #expect(AppStoreIcon.match(bank, name: "Bank", scheme: "bank") == nil)
        let timer = [app(1279716547, "Timer Plus – Trainings-Timer", "com.vgfit.timerplus")]
        #expect(AppStoreIcon.match(timer, name: "Timer", scheme: "timer") == nil)
        // Apple's apps come only from the catalog.
        let camera = [app(1584216193, "Camera", "com.apple.camera")]
        #expect(AppStoreIcon.match(camera, name: "Camera", scheme: "halide") == nil)
        #expect(AppStoreIcon.match(camera, name: "Camera", scheme: "obscura") == nil)
        #expect(AppStoreIcon.match(camera, name: "Camera", scheme: "camera") == nil)
        let facetime = [app(1110145091, "FaceTime", "com.apple.facetime")]
        #expect(AppStoreIcon.match(facetime, name: "FaceTime", scheme: "whatsapp-call") == nil)
        let stocks = [app(1069512882, "Stocks", "com.apple.stocks")]
        #expect(AppStoreIcon.match(stocks, name: "Stocks", scheme: "stocks-app") == nil)
        // Several apps share the name.
        let ivoryUS = [app(6761933603, "Ivory - Learn piano", "com.ivory.piano.app"),
                       app(6444602274, "Ivory for Mastodon by Tapbots", "com.tapbots.Ivory"),
                       app(6741870646, "IVORY", "")]
        #expect(AppStoreIcon.match(ivoryUS, name: "Ivory", scheme: "ivory") == nil)
        // A lower result, a partial word, or nothing.
        #expect(AppStoreIcon.match([app(1, "Pocket Casts", "au.pocketcasts"), app(888422857, "Overcast", "fm.overcast.overcast")],
                                   name: "Overcast", scheme: "overcast") == nil)
        #expect(AppStoreIcon.match(overcast, name: "Over", scheme: "overcast") == nil)
        #expect(AppStoreIcon.match([], name: "Overcast", scheme: "overcast") == nil)
    }

    @Test func oldShortcutsStillLoadAndNewFieldsRoundTrip() throws {
        let old = try JSONDecoder().decode(AppShortcut.self, from: Data("""
        {"id": "a", "name": "A", "icon": "star", "tint": "blue", "target": {"url": "a://"}}
        """.utf8))
        #expect(old.appStoreID == nil && old.usesOwnIcon == nil && old.showsAppIcon)
        let unchanged = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        #expect(!unchanged.contains("appStoreID") && !unchanged.contains("usesOwnIcon"))
        var ivory = AppShortcut(id: "ivory", name: "Ivory", target: .shortcut("Ivory"))
        ivory.appStoreID = 42
        ivory.usesOwnIcon = true
        #expect(try JSONDecoder().decode(AppShortcut.self, from: JSONEncoder().encode(ivory)) == ivory)
    }

    @Test func whichIconShows() {
        #expect(spotify.appIconID == 324684580 && !spotify.searchesAppStore)
        #expect(LauncherApp.shortcut(spotify).appIconID == 324684580)
        var own = spotify
        own.usesOwnIcon = true
        #expect(own.appIconID == nil && !own.searchesAppStore)
        // Catalog apps are found by scheme or exact name on every path, never searched.
        let wallet = AppShortcut(id: "wallet", name: "Wallet", target: .shortcut("Wallet"))
        #expect(wallet.appIconID == 1160481993 && !wallet.searchesAppStore)
        let music = AppShortcut(id: "m", name: "Meine Musik", target: .url("music://"))
        #expect(music.appIconID == 1108187390 && !music.searchesAppStore)
        // A link names its app by scheme only; a web link has none, and is not searched.
        let others = [("Mail", "protonmail://"), ("Calendar", "x-fantastical3://"), ("Music", "deezer://"), ("Notes", "bear://")]
        for (name, link) in others {
            let shortcut = AppShortcut(id: "x", name: name, target: .url(link))
            #expect(shortcut.appIconID == nil && shortcut.searchesAppStore, "\(name)")
        }
        let web = AppShortcut(id: "s", name: "Maps", target: .url("https://www.google.com/maps"))
        #expect(web.appIconID == nil && !web.searchesAppStore)
        // In the catalog but not in the App Store: the symbol.
        let store = ShortcutCatalog.entry(id: "app-store")!.shortcut(id: "app-store")
        #expect(store.appIconID == nil && !store.searchesAppStore)
        // A shortcut in the Shortcuts app is no app to search for; a link to an unknown app is.
        let runs = AppShortcut(id: "ivory", name: "Ivory", target: .shortcut("Ivory"))
        #expect(runs.appIconID == nil && !runs.searchesAppStore)
        var ivory = AppShortcut(id: "ivory", name: "Ivory", target: .url("ivory://"))
        #expect(ivory.appIconID == nil && ivory.searchesAppStore)
        ivory.appStoreID = 42
        #expect(ivory.appIconID == 42 && !ivory.searchesAppStore)
    }

    @Test func catalogIDsAreUnique() {
        let ids = ShortcutCatalog.entries.compactMap(\.appStoreID)
        #expect(Set(ids).count == ids.count)
        #expect(ShortcutCatalog.entry(id: "t3-code")?.appStoreID == 6787819824)
    }

    @Test func chatAddsUseTheCatalogAndTheChosenIcon() {
        let wallet = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "Wallet", shortcutName: "Wallet"), shortcuts: [],
                                          miniApps: [])
        guard case .add(let added, _) = wallet else { Issue.record("no add"); return }
        #expect(added.appIconID == 1160481993 && !added.searchesAppStore)
        let headphones = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "Spotify", icon: "🎧"), shortcuts: [],
                                              miniApps: [])
        guard case .add(let own, _) = headphones else { Issue.record("no add"); return }
        #expect(own.icon == "🎧" && own.usesOwnIcon == true && own.appIconID == nil)
    }

    @Test func chatEditsDropTheOldApp() {
        var found = AppShortcut(id: "ivory", name: "Ivory", target: .url("ivory://"))
        found.appStoreID = 42
        func edited(_ command: ShortcutCommand) -> AppShortcut? {
            guard case .update(let shortcut) = ShortcutPlanner.plan(command, shortcuts: [found], miniApps: []) else { return nil }
            return shortcut
        }
        let icon = edited(ShortcutCommand(action: .edit, name: "Ivory", icon: "🐘"))
        #expect(icon?.icon == "🐘" && icon?.usesOwnIcon == true && icon?.appIconID == nil)
        #expect(edited(ShortcutCommand(action: .edit, name: "Ivory", newName: "Mastodon"))?.appStoreID == nil)
        let relinked = edited(ShortcutCommand(action: .edit, name: "Ivory", url: "spotify://"))
        #expect(relinked?.appStoreID == nil && relinked?.appIconID == 324684580)
        #expect(edited(ShortcutCommand(action: .edit, name: "Ivory", color: "red"))?.appStoreID == 42)
    }
}
