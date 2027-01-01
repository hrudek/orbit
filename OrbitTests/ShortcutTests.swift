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
        let apps = pins.apps(miniApps: [steps], shortcuts: [spotify])
        #expect(apps.map(\.ref) == [.shortcut("spotify"), .miniApp(steps.id)])
        #expect(apps.first?.name == "Spotify")
        #expect(apps.first?.destination == nil)
        #expect(apps.last?.destination == .miniApp(steps.id))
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
        #expect(store.all() == [run, renamed])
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
        #expect(ShortcutCatalog.entry(named: "Acme Bank") == nil)
        #expect(ShortcutCatalog.entry(for: URL(string: "spotify://album")!)?.id == "spotify")
        #expect(ShortcutCatalog.search("spo").map(\.id) == ["spotify"])
        #expect(ShortcutCatalog.entry(named: "iOS-Files-App")?.id == "files")
        #expect(ShortcutCatalog.entry(named: "Dateien")?.id == "files")
        #expect(ShortcutCatalog.entry(named: "die Einstellungen-App") == nil)
        #expect(ShortcutCatalog.entry(named: "Messenger") == nil, "Two letters off is a suggestion, not a match")
    }

    @Test func suggestsTheClosestNames() {
        #expect(ShortcutCatalog.closest(to: "Datein") == ["Dateien"])
        #expect(ShortcutCatalog.closest(to: "Fles") == ["Files"])
        #expect(ShortcutCatalog.closest(to: "Erinerungn") == ["Erinnerungen"])
        #expect(ShortcutCatalog.closest(to: "SMS und Nachrichten") == ["Nachrichten"])
        #expect(ShortcutCatalog.closest(to: "Zzyzx Planner").isEmpty)
        #expect(ShortcutCatalog.closest(to: "Acme Bank").isEmpty)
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

@Suite("Shortcut routing")
struct ShortcutRoutingTests {
    private func command(_ prompt: String, shortcuts: [MiniAppRef] = []) -> ShortcutCommand? {
        guard case .shortcut(let command) = PromptRouter.intent(of: prompt, apps: [sleepApp], shortcuts: shortcuts) else {
            return nil
        }
        return command
    }

    @Test("Adding a shortcut never builds", arguments: [
        ("füge einen Shortcut zu der T3 Code-App hinzu", "T3 Code", false),
        ("Füge eine Verknüpfung zu Spotify hinzu", "Spotify", false),
        ("add a shortcut to Spotify", "Spotify", false),
        ("Add a Spotify shortcut", "Spotify", false),
        ("Kannst du bitte einen Shortcut für Google Maps anlegen?", "Google Maps", false),
        ("erstelle eine Verknüpfung zur Notizen-App", "Notizen", false),
        ("add a shortcut to Spotify and pin it to the dock", "Spotify", true),
        ("Füge einen Shortcut zu WhatsApp in der Seitenleiste hinzu", "WhatsApp", true),
    ] as [(String, String, Bool)])
    func adds(_ prompt: String, _ name: String, _ pin: Bool) {
        #expect(command(prompt) == ShortcutCommand(action: .add, name: name, pin: pin))
    }

    @Test("Real phrasings name only the app", arguments: [
        ("erstelle einen Shortcut zu der iOS-Files-App und pinne es im Dock fest", ShortcutCommand.Action.add, "Files", true),
        ("leg mir Spotify ins Dock", .pin, "Spotify", false),
        ("pinne Claude ans Dock", .pin, "Claude", false),
        ("Shortcut für die Einstellungen-App", .add, "Einstellungen", false),
        ("add Files to my dock", .pin, "Files", false),
        ("erstelle eine Verknüpfung zur Dateien-App und leg sie ins Dock", .add, "Dateien", true),
        ("füge einen Shortcut zu Spotify hinzu und pinne ihn in der Seitenleiste fest", .add, "Spotify", true),
        ("create a shortcut for the iPhone Notes app and then pin it to the sidebar", .add, "Notes", true),
        ("pinne die Apple-Musik-App im Dock fest", .pin, "Musik", false),
    ] as [(String, ShortcutCommand.Action, String, Bool)])
    func realPhrasings(_ prompt: String, _ action: ShortcutCommand.Action, _ name: String, _ pin: Bool) {
        #expect(command(prompt) == ShortcutCommand(action: action, name: name, pin: pin))
    }

    @Test func addWithALink() {
        #expect(command("add a shortcut to https://github.com/hrudek") == ShortcutCommand(action: .add, name: "", url: "https://github.com/hrudek"))
        #expect(command("Füge einen Link zu obsidian://open hinzu")?.url == "obsidian://open")
    }

    @Test("Pinning goes to the shortcut path", arguments: [
        ("pin Spotify to the dock", "Spotify"),
        ("Pinne Spotify ans Dock", "Spotify"),
        ("add Spotify to the sidebar", "Spotify"),
        ("pin Spotify to the Library", "Spotify"),
        ("Pinne Spotify an die Bibliothek", "Spotify"),
        ("Hefte T3 Code an die Seitenleiste", "T3 Code"),
    ] as [(String, String)])
    func pins(_ prompt: String, _ name: String) {
        #expect(command(prompt) == ShortcutCommand(action: .pin, name: name))
    }

    @Test("The library is a place only in a clear pin phrase", arguments: [
        ("pin Spotify", ShortcutCommand.Action.pin, "Spotify"),
        ("pin Sleep", .pin, "Sleep"),
        ("Hefte Sleep an", .pin, "Sleep"),
        ("add Spotify to my library", .pin, "Spotify"),
        ("put Spotify in the library, please", .pin, "Spotify"),
        ("add the Sleep app to my library", .pin, "Sleep"),
        ("add my new Sleep app to my library", .pin, "Sleep"),
        ("add Sleep app to my library", .pin, "Sleep"),
        ("add my new Sleep widget to the dock", .pin, "Sleep"),
        ("füge Spotify zur Bibliothek hinzu", .pin, "Spotify"),
        ("Spotify in der Bibliothek anpinnen", .pin, "Spotify"),
        ("füge Spotify zu meiner Bibliothek hinzu", .pin, "Spotify"),
        ("Spotify in meiner Bibliothek anpinnen", .pin, "Spotify"),
        ("füge die App Spotify zur Bibliothek hinzu", .pin, "Spotify"),
        ("Spotify in die Bibliothek legen", .pin, "Spotify"),
        ("Spotify: in die Bibliothek legen", .pin, "Spotify"),
        ("Koffer packen in die Bibliothek legen", .pin, "Koffer packen"),
        ("füge Koffer packen zur Bibliothek hinzu", .pin, "Koffer packen"),
        ("add the Sleep app and the Books app to my library", .pin, "Sleep"),
        ("Put the Sleep app and the Books app in my library", .pin, "Sleep"),
        ("Die Sleep-App und die Books-App zur Bibliothek hinzufügen", .pin, "Sleep"),
        ("add the habit tracker Streaks to my library", .pin, "habit tracker Streaks"),
        ("add Zelda: Echoes to my library", .pin, "Zelda Echoes"),
        ("Zelda: Echoes in die Bibliothek legen", .pin, "Zelda Echoes"),
        ("add the calendar app Fantastical to my library", .pin, "Fantastical"),
        ("füge die Kalender-App Fantastical zur Bibliothek hinzu", .pin, "Fantastical"),
        ("Kannst du Spotify in meine Bibliothek packen", .pin, "Spotify"),
        ("Kannst du Spotify zur Bibliothek hinzufügen, bitte", .pin, "Spotify"),
        ("I want to add Spotify to my library", .pin, "Spotify"),
        ("Spotify, pin it to the library", .pin, "Spotify"),
        ("Spotify: add to my library", .pin, "Spotify"),
        ("in my library put Spotify", .pin, "Spotify"),
        ("the Sleep app, add it to my library", .pin, "Sleep"),
        ("Spotify in der Bibliothek anpinnen und öffnen", .pin, "Spotify"),
        ("remove Spotify from my library", .unpin, "Spotify"),
        ("entferne Spotify aus der Bibliothek", .unpin, "Spotify"),
        ("make a shortcut to Spotify and pin it to the library", .add, "Spotify"),
    ] as [(String, ShortcutCommand.Action, String)])
    func libraryPins(_ prompt: String, _ action: ShortcutCommand.Action, _ name: String) {
        #expect(command(prompt) == ShortcutCommand(action: action, name: name, pin: action == .add))
    }

    @Test("A request to build an app about a library builds", arguments: [
        "Create an app for my book library",
        "Make a music library widget",
        "add a new widget for library opening hours",
        "Create an app that adds books to my library",
        "add a widget for new books in my library",
        "Make an app to pin recipes to my library",
        "Erstelle eine App für meine Bibliothek",
    ])
    func libraryBuilds(_ prompt: String) {
        #expect(PromptRouter.intent(of: prompt, apps: [sleepApp]) == .build)
    }

    @Test("Changing, describing or taking from a library never pins", arguments: [
        "Update the Books app: add books from my library",
        "Please change the Sleep app and add it to my library",
        "Add widget for books in my library",
        "App to add books to my library",
        "Add widget for books in my sidebar",
        "add books from my library",
        "füge Bücher aus der Bibliothek hinzu",
        "add Spotify from the dock",
        "Improve Books: put covers in my library",
        "In the Books app, add books to my library",
        "In der Bücher-App: füge Cover zu meiner Bibliothek hinzu",
        "In der Bücher-App Cover zur Bibliothek hinzufügen",
        "Lass die Bücher-App Cover in die Bibliothek legen",
        "Die Bücher-App soll Bücher zu meiner Bibliothek hinzufügen",
        "The Books app should add books to my library",
        "pin the best recipes",
        "Pinne den Termin an",
    ])
    func neverPins(_ prompt: String) {
        #expect(command(prompt) == nil)
    }

    @Test func pinWithoutAPlaceNeedsAKnownApp() {
        #expect(command("pin Library") == nil)
        #expect(command("pin the Library app", shortcuts: [MiniAppRef(id: "library", name: "Library")])
            == ShortcutCommand(action: .pin, name: "Library"))
    }

    @Test func aKindOfAppIsNotItsName() {
        let known = [MiniAppRef(id: "s", name: "Streaks"), MiniAppRef(id: "h", name: "Habit Tracker Pro")]
        #expect(command("add the habit tracker Streaks to my library", shortcuts: known)?.name == "Streaks")
        #expect(command("pin the habit tracker Streaks", shortcuts: known)?.name == "Streaks")
        #expect(command("pin Habit Tracker Pro", shortcuts: known)?.name == "Habit Tracker Pro")
    }

    @Test("An unclear name asks and never takes another app", arguments: [
        "add the calendar app Fantastical to my library",
        "add the calendar Fantastical to my library",
        "Verbessere Kalender: Cover in die Bibliothek legen",
        "Kalender: Cover in die Bibliothek legen",
        "add WhatsApp Business to my library",
    ])
    func unclearNamesAsk(_ prompt: String) throws {
        let calendar = AppShortcut(id: "calendar", name: "Calendar", target: .url("calshow://"), catalogID: "calendar")
        for shortcuts in [[], [calendar]] {
            let plan = ShortcutPlanner.plan(try #require(command(prompt)), shortcuts: shortcuts, miniApps: [])
            guard case .unknownApp = plan else { Issue.record("\(plan)"); continue }
        }
    }

    @Test func aVerbInANameStays() {
        let known = [MiniAppRef(id: "k", name: "Koffer packen")]
        for (prompt, action) in [("pin Koffer packen", ShortcutCommand.Action.pin), ("Koffer packen anpinnen", .pin),
                                 ("unpin Koffer packen", .unpin), ("öffne den Shortcut Koffer packen", .open)] {
            #expect(command(prompt, shortcuts: known) == ShortcutCommand(action: action, name: "Koffer packen"))
        }
    }

    @Test func unpins() {
        #expect(command("unpin Spotify") == ShortcutCommand(action: .unpin, name: "Spotify"))
        #expect(command("entferne Spotify aus der Seitenleiste") == ShortcutCommand(action: .unpin, name: "Spotify"))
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
        guard case .add(let t3, pin: false) = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "T3 Code"), shortcuts: [], miniApps: []) else {
            Issue.record("no add"); return
        }
        #expect(t3.target == .url("t3code://"))
        #expect(t3.id == "t3-code")
        #expect(t3.catalogID == "t3-code")
        guard case .unknownApp(let bank, pin: true) = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "acme bank", pin: true),
                                                                       shortcuts: [], miniApps: []) else {
            Issue.record("no proposal"); return
        }
        #expect(bank.name == "Acme Bank")
        #expect(bank.target == .shortcut("Acme Bank"))
        #expect(ShortcutReplies.added(bank, pinned: true).contains("Shortcuts-app shortcut “Acme Bank”"))
    }

    @Test func addTwiceKeepsOne() {
        #expect(ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "spotify"), shortcuts: [spotify], miniApps: [])
            == .exists(spotify, pin: false))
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
        #expect(ShortcutPlanner.plan(ShortcutCommand(action: .pin, name: "Sleep"), shortcuts: [], miniApps: [sleepApp])
            == .pin(.miniApp("sleep"), name: "Sleep"))
        guard case .add(let added, pin: true) = ShortcutPlanner.plan(ShortcutCommand(action: .pin, name: "Netflix"),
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

    private func session(_ engine: any ChatEngine, _ recorder: Recorder,
                         fast: (@MainActor () throws -> any ChatEngine)? = nil) -> ChatSession {
        let session = ChatSession(apps: { [sleepApp] }, shortcuts: { recorder.shortcuts }, synced: { false },
                                  makeFastEngine: fast) { engine }
        session.actions = ChatActions(
            build: { _, _ in recorder.built += 1 },
            delete: { recorder.deletedMiniApps.append($0) },
            saveShortcut: { shortcut in
                recorder.shortcuts.removeAll { $0.id == shortcut.id }
                recorder.shortcuts.append(shortcut)
            },
            deleteShortcut: { shortcut in
                recorder.shortcuts.removeAll { $0.id == shortcut.id }
                recorder.pins.unpin(.shortcut(shortcut.id))
            },
            openShortcut: { recorder.opened.append($0) },
            setPin: { ref, on in
                if on { try recorder.pins.pin(ref) } else { recorder.pins.unpin(ref) }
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
        #expect(chat.messages.last?.text == "Added “T3 Code” to your apps.")
        #expect(chat.messages.last?.card == nil)
        chat.send("pin Spotify to the dock")
        #expect(recorder.pins.library == [.shortcut("spotify")])
    }

    @Test func pinningAWidgetSaysWhyAndSavesNothing() throws {
        let json = WidgetOnlyTests.widgetJSON.replacingOccurrences(of: "\"id\": \"steps-widget\", \"name\": \"Steps\"",
                                                                   with: "\"id\": \"sleep\", \"name\": \"Sleep\"")
        let widget = try MiniAppManifest.decode(Data(json.utf8))
        #expect(widget.id == "sleep" && widget.isWidgetOnly)
        let recorder = Recorder()
        let chat = session(ToolChatEngine(model: ScriptedChatModel([]), data: data), recorder)
        chat.actions.setPin = { ref, _ in try recorder.pins.pin(ref, miniApps: [widget]) }
        chat.send("pin Sleep to the dock")
        #expect(recorder.pins == AppPins())
        #expect(chat.messages.last?.text == PinError.widgetOnly.errorDescription)
    }

    @Test func modelAddsAndPins() async {
        let recorder = Recorder()
        let model = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "s", name: "manage_shortcut", arguments: [
            "action": "add", "name": "Spotify", "pin": "sidebar",
        ])])])
        let chat = session(ToolChatEngine(model: model, data: data), recorder)
        await chat.send("I'd like to get to Spotify from Orbit's sidebar")?.value
        #expect(recorder.shortcuts.map(\.id) == ["spotify"])
        #expect(recorder.pins.library == [.shortcut("spotify")])
        #expect(chat.messages.last?.text == "Added “Spotify” to your apps and pinned it to the Library.")
        #expect(model.requests.first?.tools.contains { $0.name == "manage_shortcut" } == true)
        #expect(model.requests.first?.system.contains("T3 Code") == true)
    }

    @Test func deleteWaitsForConfirmation() async {
        let recorder = Recorder()
        recorder.shortcuts = [spotify]
        try? recorder.pins.pin(.shortcut("spotify"))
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
        #expect(recorder.pins.library.isEmpty)
        #expect(chat.messages.last?.text == "“Spotify” deleted.")
        chat.confirmDelete(in: card)
        #expect(chat.messages.last?.text == "“Spotify” deleted.")
    }

    @Test func typedDeleteCanBeCancelled() {
        let recorder = Recorder()
        recorder.shortcuts = [spotify]
        let chat = session(DemoChat.engine(data: data), recorder)
        chat.send("lösche den Shortcut Spotify")
        #expect(chat.messages.last?.card == .confirmDeleteShortcut(spotify))
        #expect(chat.messages.last?.text == "Delete the shortcut “Spotify”? The app itself stays installed.")
        chat.cancelCard(in: chat.messages.last!)
        #expect(recorder.shortcuts == [spotify])
        #expect(chat.messages.last?.text == "Okay, “Spotify” stays.")
    }

    @Test func aTypedAddAndPinSucceedsSilently() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder)
        chat.send("erstelle mir einen Shortcut zur ChatGPT-App und lege ihn auf meinen Dock")
        #expect(recorder.pins.library == [.shortcut("chatgpt")])
        #expect(chat.silentSuccess == "“ChatGPT” added to the Library")
        #expect(chat.messages.map(\.role) == [.user, .assistant])
    }

    @Test func pinOpenAndUpdateSucceedSilently() {
        let recorder = Recorder()
        recorder.shortcuts = [spotify]
        let pin = session(DemoChat.engine(data: data), recorder)
        pin.send("pin Spotify to the dock")
        #expect(pin.silentSuccess == "“Spotify” added to the Library")
        let open = session(DemoChat.engine(data: data), recorder)
        open.send("open Spotify")
        #expect(recorder.opened == [spotify])
        #expect(open.silentSuccess != nil)
        let add = session(DemoChat.engine(data: data), recorder)
        add.send("add a shortcut to Spotify")
        #expect(add.silentSuccess == nil, "Already there: the reply says so")
    }

    @Test func confirmationsFailuresAndSetupStepsOpenTheChat() {
        let recorder = Recorder()
        recorder.shortcuts = [spotify]
        let delete = session(DemoChat.engine(data: data), recorder)
        delete.send("lösche den Shortcut Spotify")
        #expect(delete.silentSuccess == nil)
        let missing = session(DemoChat.engine(data: data), recorder)
        missing.send("pin Nonexistentapp to the dock")
        #expect(missing.silentSuccess == nil)
        let unknown = session(DemoChat.engine(data: data), recorder)
        unknown.send("add a shortcut to Zzyzx Planner")
        #expect(unknown.silentSuccess == nil, "An unknown app asks first")
        let fallback = session(DemoChat.engine(data: data), recorder)
        fallback.send("add a shortcut to Zzyzx Planner")
        fallback.send("yes")
        #expect(fallback.messages.last?.text.contains("Shortcuts app") == true, "The setup step to read")

        struct Full: Error {}
        let failing = session(DemoChat.engine(data: data), recorder)
        failing.actions.setPin = { _, _ in throw Full() }
        failing.send("add a shortcut to ChatGPT and pin it to the dock")
        #expect(recorder.shortcuts.contains { $0.id == "chatgpt" })
        #expect(failing.silentSuccess == nil)
    }

    @Test("Well-known apps come from the catalog", arguments: [
        ("erstelle einen Shortcut für Claude", "claude"),
        ("erstelle mir einen Shortcut zur Claude-App", "claude"),
        ("füge einen Shortcut zu Claude hinzu", "claude"),
        ("add a shortcut to the Claude app", "claude"),
        ("erstelle mir einen Shortcut zur ChatGPT-App und lege ihn auf meinen Dock", "chatgpt"),
        ("Shortcut für Chat GPT erstellen", "chatgpt"),
        ("erstelle einen Shortcut zu der iOS-Files-App und pinne es im Dock fest", "files"),
        ("erstelle eine Verknüpfung zur Dateien-App", "files"),
        ("add Files to my dock", "files"),
        ("leg mir Spotify ins Dock", "spotify"),
        ("pinne Claude ans Dock", "claude"),
        ("pinne die Apple-Musik-App im Dock fest", "music"),
    ])
    func wellKnownApps(_ prompt: String, _ id: String) {
        let recorder = Recorder()
        session(DemoChat.engine(data: data), recorder).send(prompt)
        #expect(recorder.shortcuts.map(\.catalogID) == [id])
    }

    @Test func theModelEchoingAKnownAppAsShortcutNameGetsItsLink() {
        let plan = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "Claude", shortcutName: "Claude"), shortcuts: [], miniApps: [])
        guard case .add(let claude, pin: false) = plan else { Issue.record("no add"); return }
        #expect(claude.target == .url("claude://"))
        let named = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "Claude", shortcutName: "Open Claude"), shortcuts: [],
                                         miniApps: [])
        guard case .add(let own, pin: false) = named else { Issue.record("no add"); return }
        #expect(own.target == .shortcut("Open Claude"))
    }

    @Test func anUnknownAppAsksAndAYesAddsTheFallback() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder)
        chat.send("erstelle einen Shortcut für Zzyzx Planner und leg ihn ins Dock")
        #expect(recorder.shortcuts.isEmpty)
        let ask = chat.messages.last!
        guard case .confirmFallback(let proposed, pin: true) = ask.card else { Issue.record("no question"); return }
        #expect(proposed.target == .shortcut("Zzyzx Planner"))
        #expect(ask.text.hasPrefix("I understood “Zzyzx Planner”"))
        #expect(ask.text.contains("Shortcuts-app shortcut “Zzyzx Planner”"))
        #expect(chat.silentSuccess == nil)
        chat.send("ja, mach so")
        #expect(recorder.shortcuts.map(\.target) == [.shortcut("Zzyzx Planner")])
        #expect(recorder.pins.library == [.shortcut(recorder.shortcuts[0].id)])
        #expect(chat.messages.last?.text.contains("Shortcuts-app shortcut “Zzyzx Planner”") == true)
    }

    @Test func aCommandWhileTheQuestionIsOpenIsNoNameCorrection() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder)
        chat.send("erstelle einen Shortcut für Zzyzx Planner")
        guard case .confirmFallback = chat.messages.last?.card else { Issue.record("no question"); return }
        chat.send("Spotify öffnen")
        #expect(recorder.shortcuts.isEmpty)
    }

    @Test func theExactReportedSentenceAddsFilesAndPinsIt() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder)
        chat.send("erstelle einen Shortcut zu der iOS-Files-App und pinne es im Dock fest")
        #expect(recorder.shortcuts.map(\.target) == [.url("shareddocuments://")])
        #expect(recorder.pins.library == [.shortcut(recorder.shortcuts[0].id)])
        #expect(chat.messages.last?.card == nil)
    }

    @Test func aNearMissSuggestsTheClosestApp() {
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder)
        chat.send("füge einen Shortcut zu Fles hinzu")
        #expect(chat.messages.last?.text.hasPrefix("Did you mean “Files”?") == true)
        chat.send("Files")
        #expect(recorder.shortcuts.map(\.catalogID) == ["files"])
    }

    static let reported = "erstelle einen Shortcut zu der iOS-Files-App und pinne es im Dock fest"

    struct Offline: ChatModel {
        func respond(_ request: ChatModelRequest) async throws -> ChatModelReply { throw AIError.network("offline") }
    }

    @Test func theFastModelReadsTheFirstPromptAndTheInstantPillStays() async {
        let recorder = Recorder()
        let fast = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "s", name: "manage_shortcut", arguments: [
            "action": "add", "name": "Files", "pin": "dock",
        ])])])
        let main = ScriptedChatModel([])
        let chat = session(ToolChatEngine(model: main, data: data), recorder, fast: { ToolChatEngine(model: fast, data: self.data) })
        let run = chat.send(Self.reported)
        #expect(run != nil)
        #expect(chat.routing, "The home screen shows Working … meanwhile")
        await run?.value
        #expect(!chat.routing)
        #expect(fast.requests.count == 1)
        #expect(fast.requests.first?.tools.contains { $0.name == "manage_shortcut" } == true)
        #expect(main.requests.isEmpty)
        #expect(recorder.shortcuts.map(\.target) == [.url("shareddocuments://")])
        #expect(recorder.pins.library == [.shortcut("files")])
        #expect(chat.silentSuccess != nil, "A finished instant action shows only the pill")
    }

    @Test func laterTurnsUseTheMainModel() async {
        let recorder = Recorder()
        let fast = ScriptedChatModel([ChatModelReply(text: "Hi!")])
        let main = ScriptedChatModel([ChatModelReply(text: "Sure.")])
        let chat = session(ToolChatEngine(model: main, data: data), recorder, fast: { ToolChatEngine(model: fast, data: self.data) })
        await chat.send("hello")?.value
        #expect(chat.silentSuccess == nil, "A real answer opens the chat")
        let next = chat.send("and pin Spotify to the dock")
        #expect(!chat.routing)
        await next?.value
        #expect(fast.requests.count == 1)
        #expect(main.requests.count == 1)
    }

    @Test func offlineTheRuleRouterStepsIn() async {
        let recorder = Recorder()
        let main = ScriptedChatModel([])
        let chat = session(ToolChatEngine(model: main, data: data), recorder, fast: { ToolChatEngine(model: Offline(), data: self.data) })
        await chat.send(Self.reported)?.value
        #expect(recorder.shortcuts.map(\.catalogID) == ["files"])
        #expect(recorder.pins.library == [.shortcut("files")])
        #expect(chat.silentSuccess != nil)
    }

    @Test func aRejectedFastModelFallsBackToTheMainModel() async {
        struct UnknownModel: ChatModel {
            func respond(_ request: ChatModelRequest) async throws -> ChatModelReply {
                throw AIError.badRequest(.anthropic, "model: not found")
            }
        }
        let main = ScriptedChatModel([ChatModelReply(text: "Hello.")])
        let chat = session(ToolChatEngine(model: main, data: data), Recorder(), fast: { ToolChatEngine(model: UnknownModel(), data: self.data) })
        await chat.send("How did I sleep?")?.value
        #expect(main.requests.count == 1)
        #expect(chat.messages.last?.text == "Hello.")
    }

    @Test func withoutAProviderTheRuleRouterDecides() {
        struct NoKey: Error {}
        let recorder = Recorder()
        let chat = session(DemoChat.engine(data: data), recorder, fast: { throw NoKey() })
        #expect(chat.send(Self.reported) == nil)
        #expect(recorder.shortcuts.map(\.catalogID) == ["files"])
        let onDevice = session(DemoChat.engine(data: data), Recorder(), fast: { DemoChat.engine(data: self.data) })
        #expect(onDevice.send("pin Spotify to the dock") == nil, "A model without tools leaves it to the rules")
    }

    @Test func theFastModelHandsChangesToTheBuilder() async {
        let recorder = Recorder()
        let fast = ScriptedChatModel([ChatModelReply(text: "", calls: [ChatToolCall(id: "b", name: "build_miniapp", arguments: [
            "instruction": "Show deep sleep too", "app": "Sleep",
        ])])])
        let chat = session(DemoChat.engine(data: data), recorder, fast: { ToolChatEngine(model: fast, data: self.data) })
        var changed: MiniAppRef?
        chat.actions.build = { app, _ in changed = app }
        await chat.send("change Sleep to show deep sleep too")?.value
        #expect(changed == sleepApp)
        #expect(chat.handedOff)
    }

    @Test func theQuestionCanBeTappedCancelledOrCorrected() {
        let recorder = Recorder()
        let tapped = session(DemoChat.engine(data: data), recorder)
        tapped.send("add a shortcut to Zzyzx Planner")
        tapped.confirmFallback(in: tapped.messages.last!)
        #expect(recorder.shortcuts.count == 1)

        let cancelled = Recorder()
        let no = session(DemoChat.engine(data: data), cancelled)
        no.send("add a shortcut to Zzyzx Planner")
        no.cancelCard(in: no.messages.last!)
        #expect(cancelled.shortcuts.isEmpty)
        #expect(no.messages.last?.text == "Okay, nothing added.")

        let corrected = Recorder()
        let other = session(DemoChat.engine(data: data), corrected)
        other.send("pin Chatgbd to the dock")
        #expect(corrected.shortcuts.isEmpty)
        other.send("ChatGPT")
        #expect(corrected.shortcuts.map(\.catalogID) == ["chatgpt"])
        #expect(corrected.pins.library == [.shortcut("chatgpt")])
        #expect(other.messages.dropLast().last?.card == nil, "The question is answered")
    }

    @Test func yesMeansOnlyYes() {
        #expect(ShortcutReplies.isYes("ja, mach so"))
        #expect(ShortcutReplies.isYes("Yes please"))
        #expect(ShortcutReplies.isYes("ok"))
        #expect(!ShortcutReplies.isYes("ja, aber für Notion"))
        #expect(!ShortcutReplies.isYes("nein"))
        #expect(!ShortcutReplies.isYes("mach so"))
    }

    @Test func answersAndLaterTurnsOpenTheChat() async {
        let recorder = Recorder()
        let model = ScriptedChatModel([ChatModelReply(text: "It’s sunny.")])
        let chat = session(ToolChatEngine(model: model, data: data), recorder)
        let task = chat.send("how is the weather?")
        #expect(chat.silentSuccess == nil, "Still working")
        await task?.value
        #expect(chat.silentSuccess == nil)
        let second = session(DemoChat.engine(data: data), recorder)
        second.send("add a shortcut to Spotify")
        second.send("pin Spotify to the dock")
        #expect(second.silentSuccess == nil, "Only the first exchange of a fresh chat")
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
        #expect(ShortcutCatalog.entry(id: "app-store")!.shortcut(id: "app-store").appIconID == nil)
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
        #expect(added.appIconID == 1160481993)
        let headphones = ShortcutPlanner.plan(ShortcutCommand(action: .add, name: "Spotify", icon: "🎧"), shortcuts: [],
                                              miniApps: [])
        guard case .add(let own, _) = headphones else { Issue.record("no add"); return }
        #expect(own.icon == "🎧" && own.usesOwnIcon == true && own.appIconID == nil)
    }

    @Test func chatEdits() {
        func edited(_ command: ShortcutCommand) -> AppShortcut? {
            let plan = ShortcutPlanner.plan(command, shortcuts: [spotify], miniApps: [])
            guard case .update(let shortcut) = plan else { return nil }
            return shortcut
        }
        let icon = edited(ShortcutCommand(action: .edit, name: "Spotify", icon: "🐘"))
        #expect(icon?.icon == "🐘" && icon?.usesOwnIcon == true && icon?.appIconID == nil)
        #expect(edited(ShortcutCommand(action: .edit, name: "Spotify", url: "deezer://"))?.appIconID == nil)
        #expect(edited(ShortcutCommand(action: .edit, name: "Spotify", url: "music://"))?.appIconID == 1108187390)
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

    @Test func letters() {
        #expect((0..<3).map(AppStoreIcon.letter) == ["A", "B", "C"])
        #expect(AppStoreIcon.index(ofLetter: "B", count: 2) == 1)
        #expect(AppStoreIcon.index(ofLetter: " b. ", count: 2) == 1)
        #expect(AppStoreIcon.index(ofLetter: "(a)", count: 1) == 0)
        #expect(AppStoreIcon.index(ofLetter: "C", count: 2) == nil)
        #expect(AppStoreIcon.index(ofLetter: "Bb", count: 2) == nil)
        #expect(AppStoreIcon.index(ofLetter: "", count: 2) == nil)
    }

    @Test func aChosenIconComesFirstAndAnOwnIconWins() throws {
        let old = try JSONDecoder().decode(AppShortcut.self, from: Data("""
        {"id": "a", "name": "A", "icon": "star", "tint": "blue", "target": {"url": "spotify://"}, "usesOwnIcon": true}
        """.utf8))
        #expect(old.appStoreID == nil && old.appIconID == nil)
        var chosen = spotify
        chosen.useAppIcon(42)
        #expect(chosen.appIconID == 42)
        #expect(try JSONDecoder().decode(AppShortcut.self, from: JSONEncoder().encode(chosen)) == chosen)
        chosen.target = .url("deezer://")
        #expect(chosen.appIconID == 42)
        chosen.usesOwnIcon = true
        #expect(chosen.appIconID == nil)
        chosen.useAppIcon(7)
        #expect(chosen.appIconID == 7)
        chosen.dropAppIcon()
        #expect(chosen.appStoreID == nil && chosen.appIconID == nil)
    }

    @MainActor
    final class Recorder {
        var shortcuts: [AppShortcut]
        var searches: [String] = []
        var results: [AppStoreIcon.App]

        init(_ shortcuts: [AppShortcut], results: [AppStoreIcon.App]) {
            self.shortcuts = shortcuts
            self.results = results
        }
    }

    @MainActor
    private func session(_ model: ScriptedChatModel, _ recorder: Recorder) -> ChatSession {
        let data = FakeChatData(context: DataContext(snapshot: DataSnapshot(points: [:]), locale: Locale(identifier: "en_US")))
        let session = ChatSession(apps: { [] }, shortcuts: { recorder.shortcuts }) { ToolChatEngine(model: model, data: data) }
        session.actions = ChatActions(
            saveShortcut: { shortcut in
                recorder.shortcuts.removeAll { $0.id == shortcut.id }
                recorder.shortcuts.append(shortcut)
            },
            searchAppIcons: { query in
                recorder.searches.append(query)
                return recorder.results
            })
        return session
    }

    private func find(_ query: String? = nil) -> ChatModelReply {
        var arguments: [String: JSONValue] = ["shortcut": "Halide"]
        if let query { arguments["query"] = .string(query) }
        return ChatModelReply(text: "", calls: [ChatToolCall(id: "f", name: "find_app_icon", arguments: .object(arguments))])
    }

    private func set(_ choice: String) -> ChatModelReply {
        ChatModelReply(text: "", calls: [ChatToolCall(id: "s", name: "set_app_icon", arguments: [
            "shortcut": "Halide", "choice": .string(choice),
        ])])
    }

    @MainActor
    @Test func theChatShowsResultsAndTheTypedLetterChooses() async {
        let recorder = Recorder([camera], results: [halide, blackmagic])
        let model = ScriptedChatModel([find()])
        let chat = session(model, recorder)
        await chat.send("such mir das Icon für Halide")?.value
        #expect(recorder.searches == ["Halide"])
        #expect(chat.messages.last?.card == .chooseAppIcon(camera, [halide, blackmagic]))
        #expect(chat.messages.last?.text.contains("A: Halide Mark III - Pro Camera (Lux Optics Incorporated)") == true)
        #expect(recorder.shortcuts.first?.appStoreID == nil)
        #expect(model.requests.first?.tools.contains { $0.name == "find_app_icon" } == true)
        chat.send("A")
        #expect(recorder.shortcuts.first?.appStoreID == 885697368)
        #expect(recorder.shortcuts.first?.appIconID == 885697368)
        #expect(chat.messages.last?.text == "“Halide” now shows the icon of Halide Mark III - Pro Camera.")
        #expect(model.requests.count == 1)
    }

    @MainActor
    @Test func oneResultStillWaitsAndATapChooses() async throws {
        let recorder = Recorder([camera], results: [halide])
        let chat = session(ScriptedChatModel([find("Halide Mark III")]), recorder)
        await chat.send("Find the App Store icon for Halide")?.value
        #expect(recorder.searches == ["Halide Mark III"])
        let card = try #require(chat.messages.last)
        #expect(card.card == .chooseAppIcon(camera, [halide]))
        #expect(recorder.shortcuts.first?.appStoreID == nil)
        chat.chooseAppIcon(halide, in: card)
        #expect(recorder.shortcuts.first?.appStoreID == 885697368)
        #expect(chat.messages.last?.text == "“Halide” now shows the icon of Halide Mark III - Pro Camera.")
        chat.chooseAppIcon(halide, in: card)
        #expect(chat.messages.count == 3)
    }

    @MainActor
    @Test func theModelPassesOnTheLetterOnlyForOpenResults() async {
        let recorder = Recorder([camera], results: [halide, blackmagic])
        let model = ScriptedChatModel([set("A"), find(), set("B")])
        let chat = session(model, recorder)
        await chat.send("Use the first Halide icon")?.value
        #expect(recorder.shortcuts.first?.appStoreID == nil)
        #expect(chat.messages.last?.text == "Search for an icon for “Halide” first, then pick one.")
        await chat.send("Find the App Store icon for Halide")?.value
        await chat.send("the Blackmagic one")?.value
        #expect(recorder.shortcuts.first?.appStoreID == 6449580241)
        #expect(chat.messages.contains { $0.card != nil } == false)
    }

    @MainActor
    @Test func noneShowsTheSymbolAgain() async {
        var chosen = camera
        chosen.useAppIcon(885697368)
        let recorder = Recorder([chosen], results: [])
        let chat = session(ScriptedChatModel([set("none"), find()]), recorder)
        let halideRef = MiniAppRef(id: "halide", name: "Halide")
        #expect(PromptRouter.intent(of: "Entferne das App-Icon von Halide", apps: [], shortcuts: [halideRef]) == .answer)
        await chat.send("Remove the App Store icon from Halide")?.value
        #expect(recorder.shortcuts.first?.appStoreID == nil && recorder.shortcuts.first?.appIconID == nil)
        #expect(chat.messages.last?.text == "“Halide” shows its symbol again.")
        await chat.send("Find the App Store icon for Halide")?.value
        #expect(chat.messages.last?.text == "I found nothing for “Halide” in the App Store.")
    }

    @MainActor
    @Test func stopDuringTheSearch() async throws {
        final class Gated: ChatEngine, @unchecked Sendable {
            var calls = 0
            var gate: CheckedContinuation<Void, Never>?
            func respond(to question: String, context: ChatContext,
                         progress: @escaping @Sendable (ChatProgress) -> Void) async throws -> ChatOutcome {
                calls += 1
                if calls == 1 { return .findAppIcon(shortcut: "Halide", query: "Halide") }
                await withCheckedContinuation { gate = $0 }
                return .answer(text: "Hello", readings: [])
            }
        }
        var shortcuts = [camera]
        var pending: CheckedContinuation<[AppStoreIcon.App], Never>?
        let engine = Gated()
        let chat = ChatSession(apps: { [] }, shortcuts: { shortcuts }) { engine }
        chat.actions = ChatActions(saveShortcut: { shortcut in shortcuts = [shortcut] },
                                   searchAppIcons: { _ in await withCheckedContinuation { pending = $0 } })
        func until(_ condition: () -> Bool) async {
            for _ in 0..<1_000 where !condition() { await Task.yield() }
        }
        let search = chat.send("Find the App Store icon for Halide")
        await until { pending != nil }
        #expect(chat.isWorking)
        chat.cancel()
        #expect(!chat.isWorking)
        let next = chat.send("Hi")
        await until { engine.gate != nil }
        pending?.resume(returning: [halide])
        await search?.value
        #expect(chat.isWorking)
        #expect(chat.messages.allSatisfy { $0.card == nil })
        #expect(chat.send("Third") == nil)
        engine.gate?.resume()
        await next?.value
        #expect(!chat.isWorking)
        #expect(chat.messages.map(\.text) == ["Find the App Store icon for Halide", "Hi", "Hello"])
    }

    @MainActor
    @Test func aLetterChoosesOnlyFromTheNewestAnswer() async {
        let recorder = Recorder([camera], results: [halide, blackmagic])
        let chat = session(ScriptedChatModel([find(), ChatModelReply(text: "Sure.")]), recorder)
        await chat.send("Find the App Store icon for Halide")?.value
        await chat.send("What can you do?")?.value
        chat.send("A")
        #expect(recorder.shortcuts.first?.appStoreID == nil)
    }

    @Test("Icon requests go to the chat, apps named Icon or Symbol do not", arguments: [
        ("Entferne das App-Icon von Halide", true),
        ("remove the icon from Halide", true),
        ("lösche das Icon für Halide", true),
        ("delete the App Store icon of Halide", true),
        ("remove Halide icon", true),
        ("delete Halide's icon", true),
        ("lösche Halides Icon", true),
        ("lösche das Icon vom Halide-Shortcut", true),
        ("Delete Icon Gallery", false),
        ("Open Symbol Finder", false),
        ("Delete App Icons", false),
        ("öffne die App Icons", false),
    ])
    func iconRequests(prompt: String, toChat: Bool) {
        let apps = [MiniAppRef(id: "icon-gallery", name: "Icon Gallery"), MiniAppRef(id: "symbol-finder", name: "Symbol Finder"),
                    MiniAppRef(id: "app-icons", name: "App Icons")]
        let intent = PromptRouter.intent(of: prompt, apps: apps, shortcuts: [MiniAppRef(id: "halide", name: "Halide")])
        #expect((intent == .answer) == toChat, "\(intent)")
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
        chosen.useAppIcon(42)
        #expect(chosen.artwork == .appStore(42))
        #expect(spotify.artwork == .appStore(324684580))
        #expect(AppShortcut(id: "x", name: "X", target: .url("deezer://")).artwork == nil)
        #expect(AppShortcut(id: "h", name: "Halide", target: .shortcut("Halide")).artwork == nil)
    }
}
