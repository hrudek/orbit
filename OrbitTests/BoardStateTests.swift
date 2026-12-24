import Foundation
import Testing

enum BoardFixtures {
    static func app(_ id: String, _ families: [MiniAppWidgetFamily] = [], widgetOnly: Bool = false) throws -> MiniAppManifest {
        var app = try Fixtures.stepsManifest()
        let face = app.widgets.systemSmall
        app.id = id
        app.name = id.capitalized
        app.widgets = MiniAppWidgets()
        for family in families {
            switch family {
            case .systemSmall: app.widgets.systemSmall = face
            case .systemMedium: app.widgets.systemMedium = face
            case .systemLarge: app.widgets.systemLarge = face
            case .accessoryCircular: app.widgets.accessoryCircular = face
            default: break
            }
        }
        if widgetOnly {
            app.formatVersion = 2
            app.layout = .empty
        }
        return app
    }

    static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "orbit-board-\(UUID().uuidString)")!
    }
}

struct BoardStateTests {
    private let small = MiniAppWidgetFamily.systemSmall, medium = MiniAppWidgetFamily.systemMedium, large = MiniAppWidgetFamily.systemLarge

    private func app(_ id: String, _ families: MiniAppWidgetFamily..., widgetOnly: Bool = false) throws -> MiniAppManifest {
        try BoardFixtures.app(id, families, widgetOnly: widgetOnly)
    }

    @Test func automaticTilesPutFavoritesThenWidgetOnlyItemsFirst() throws {
        let apps = [try app("agenda", small, medium), try app("sleep", small, medium, large), try app("weather", large, widgetOnly: true),
                    try app("zen", small), try app("plain")]
        let board = BoardState(favorites: [.miniApp("zen")], apps: apps)
        #expect(board.tiles == [BoardTile(appID: "zen", family: small), BoardTile(appID: "weather", family: large),
                                BoardTile(appID: "agenda", family: small)])
        #expect(BoardState(apps: [apps[1]]).tiles == [BoardTile(appID: "sleep", family: medium)])
    }

    @Test func editedCopyKeepsHiddenItemsAndWhatHappenedMeanwhile() throws {
        let agenda = try app("agenda", small), sleep = try app("sleep", small, medium)
        var board = BoardState(favorites: [.shortcut("gone"), .miniApp("agenda")], apps: [agenda, sleep])
        board.setTile("missing", family: small)
        var draft = board
        draft.setFavorite(.miniApp("sleep"), true)
        draft.setTile("agenda", family: nil)
        draft.setTile("sleep", family: medium)
        board.launched(.miniApp("sleep"))
        board.apply(draft, items: LauncherApp.all(miniApps: [agenda, sleep], shortcuts: []))
        #expect(board.favorites == [.miniApp("agenda"), .miniApp("sleep"), .shortcut("gone")])
        #expect(board.tiles == [BoardTile(appID: "sleep", family: medium), BoardTile(appID: "missing", family: small)])
        #expect(board.recent == [.miniApp("sleep")])
        #expect(!board.automatic)
    }

    @Test func automaticModeFillsVacanciesAndACustomBoardStaysAsItIs() throws {
        let agenda = try app("agenda", small), sleep = try app("sleep", small)
        var board = BoardState(apps: [])
        #expect(board.tiles.isEmpty && board.automatic)
        board.catalogChanged(from: [], to: [agenda])
        #expect(board.tiles.map(\.appID) == ["agenda"])
        board.catalogChanged(from: [agenda], to: [agenda, sleep])
        #expect(board.tiles.map(\.appID) == ["agenda", "sleep"])
        board.setTile("agenda", family: nil)
        board.setTile("sleep", family: nil)
        #expect(!board.automatic)
        board.catalogChanged(from: [agenda, sleep], to: [agenda, sleep, try app("water", small)])
        #expect(board.tiles.isEmpty)
        board.useAutomaticLayout(for: [agenda, sleep])
        #expect(board.automatic && board.tiles.map(\.appID) == ["agenda", "sleep"])
    }

    @Test func onlyTrueAdditionsAreNewAndRemovalPrunesEverything() throws {
        let agenda = try app("agenda", small), sleep = try app("sleep", small)
        var board = BoardState(favorites: [.miniApp("agenda"), .shortcut("agenda")], apps: [agenda])
        var upgraded = agenda
        upgraded.version += 1
        board.catalogChanged(from: [agenda], to: [upgraded, sleep])
        #expect(board.unseen == ["sleep"])
        board.launched(.miniApp("agenda"))
        board.launched(.miniApp("sleep"))
        #expect(board.unseen.isEmpty && board.recent == [.miniApp("sleep"), .miniApp("agenda")])
        board.catalogChanged(from: [upgraded, sleep], to: [sleep])
        #expect(board.favorites == [.shortcut("agenda")])
        #expect(board.recent == [.miniApp("sleep")] && board.tiles.map(\.appID) == ["sleep"])
    }

    @Test func aLostFamilyFallsBackAndAWidgetOnlyConversionDropsTheFavorite() throws {
        let agenda = try app("agenda", small, medium)
        var board = BoardState(favorites: [.miniApp("agenda")], apps: [agenda])
        #expect(board.tiles == [BoardTile(appID: "agenda", family: medium)])
        board.catalogChanged(from: [agenda], to: [try app("agenda", small, widgetOnly: true)])
        #expect(board.tiles == [BoardTile(appID: "agenda", family: small)] && board.favorites.isEmpty)
        board.setTile("agenda", family: small)
        board.catalogChanged(from: [agenda], to: [try app("agenda", .accessoryCircular)])
        #expect(board.tiles.isEmpty)
    }

    @Test func recentsKeepTheLastThree() {
        var board = BoardState()
        for id in ["a", "b", "c", "a", "d"] { board.launched(.miniApp(id)) }
        #expect(board.recent == [.miniApp("d"), .miniApp("a"), .miniApp("c")])
    }

    @Test func quickAccessOnlyStandsInForMissingFavorites() throws {
        let apps = [try app("agenda", small), try app("face", .accessoryCircular, widgetOnly: true)]
            + (try ["b", "c", "d", "e", "f"].map { try app($0) })
        let items = LauncherApp.all(miniApps: apps, shortcuts: [])
        var board = BoardState(apps: apps)
        let quick = BoardContent(board, items: items)
        #expect(!quick.launchesFavorites && quick.launch.map(\.name) == ["B", "C", "D", "E"])
        board.setFavorite(.miniApp("agenda"), true)
        let favorites = BoardContent(board, items: items)
        #expect(favorites.launchesFavorites && favorites.launch.map(\.name) == ["Agenda"])
        #expect(favorites.tiles.map(\.id) == ["agenda"])
        board.setFavorite(.miniApp("agenda"), false)
        board.setTile("agenda", family: nil)
        #expect(BoardContent(board, items: items).isEmpty)
    }

    @Test func smallTilesPairUpInOrder() throws {
        let tiles = try [small, medium, small, small, small, large, small].enumerated().map { index, family in
            BoardContent.Tile(app: try app("a\(index)", family), family: family)
        }
        #expect(BoardContent.rows(tiles, single: false).map { $0.map(\.id) } == [["a0"], ["a1"], ["a2", "a3"], ["a4"], ["a5"], ["a6"]])
        #expect(BoardContent.rows(tiles, single: true).count == 7)
    }

    @Test func oldPinsBecomeFavoritesOnceAndStayUntouched() throws {
        let defaults = BoardFixtures.defaults()
        let legacy = Data(#"{"dock":["miniapp:steps","broken",7,"shortcut:steps","miniapp:gone"],"sidebar":["miniapp:steps","miniapp:face","miniapp:sleep"]}"#.utf8)
        defaults.set(legacy, forKey: AppPins.key)
        let apps = [try app("steps"), try app("sleep"), try app("face", .accessoryCircular, widgetOnly: true)]
        let store = BoardStore(defaults: defaults)
        var board = store.load(apps: apps)
        #expect(board.favorites == [.miniApp("steps"), .shortcut("steps"), .miniApp("gone"), .miniApp("sleep")])
        #expect(board.unseen.isEmpty)
        #expect(defaults.data(forKey: AppPins.key) == legacy)
        board.favorites = []
        store.save(board)
        #expect(store.load(apps: apps).favorites.isEmpty)
    }

    @Test func anUnreadableRecordIsKeptBeforeRebuilding() {
        let defaults = BoardFixtures.defaults()
        let broken = Data("{\"favorites\": 3}".utf8)
        defaults.set(broken, forKey: BoardStore.key)
        #expect(BoardStore(defaults: defaults).load(apps: []) == BoardState())
        #expect(defaults.data(forKey: BoardStore.recoveryKey) == broken)
        #expect(BoardStore(defaults: BoardFixtures.defaults()).load(apps: []).favorites.isEmpty)
    }

    @Test func unavailableFavoritesAreHiddenAndComeBack() throws {
        let steps = try app("steps")
        let board = BoardState(favorites: [.miniApp("gone"), .miniApp("steps")], apps: [steps])
        #expect(BoardContent(board, items: [.miniApp(steps)]).launch == [.miniApp(steps)])
        let gone = try app("gone")
        #expect(BoardContent(board, items: [.miniApp(gone), .miniApp(steps)]).launch == [.miniApp(gone), .miniApp(steps)])
    }
}

struct BoardLayoutTests {
    @Test(arguments: [(402, 1, 362, false), (320, 1, 280, true), (440, 1, 400, false), (600, 1, 440, false),
                      (669, 2, 306.5, false), (1000, 2, 440, false)] as [(CGFloat, Int, CGFloat, Bool)])
    func modulesFitTheWindow(_ window: CGFloat, _ columns: Int, _ module: CGFloat, _ single: Bool) {
        let layout = BoardLayout(width: window, accessibility: false)
        #expect(layout.columns == columns && layout.module == module && layout.single == single)
    }

    @Test func accessibilityTextGetsOneColumn() {
        let layout = BoardLayout(width: 1000, accessibility: true)
        #expect(layout.columns == 1 && layout.single)
    }

    @Test func tapTargetsGrowWhereThereIsRoomAndNeverOverlap() {
        let bounds = CGRect(x: 0, y: 0, width: 364, height: 170)
        let alone = TapTargets.enlarged([CGRect(x: 100, y: 60, width: 30, height: 20)], in: bounds)
        #expect(alone == [CGRect(x: 93, y: 48, width: 44, height: 44)])
        let corner = TapTargets.enlarged([CGRect(x: 16, y: 0, width: 200, height: 20)], in: bounds)
        #expect(corner == [CGRect(x: 16, y: 0, width: 200, height: 44)])
        let rows = (0..<5).map { CGRect(x: 16, y: 16 + CGFloat($0) * 22, width: 200, height: 20) }
        let targets = TapTargets.enlarged(rows + [CGRect(x: 230, y: 20, width: 20, height: 20)], in: bounds)
        for (index, target) in targets.enumerated() {
            #expect(bounds.contains(target))
            for other in targets.dropFirst(index + 1) { #expect(target.intersection(other).width * target.intersection(other).height == 0) }
        }
        #expect(targets[1].height == 22 && targets[4].height == 44)
    }

    @Test func aGlyphIsWhiteWhereverWhiteReachesThreeToOne() {
        let indigo = 0.16, green = 0.42
        #expect(!IconGlyph.isDark(onLuminance: indigo))
        #expect(IconGlyph.isDark(onLuminance: green))
        #expect(!IconGlyph.isDark(onLuminance: 0.299))
        #expect(IconGlyph.isDark(onLuminance: 0.301))
    }
}
