import Foundation
import Testing

struct LibraryIndexTests {
    private func items() throws -> [LauncherApp] {
        LauncherApp.all(miniApps: [try BoardFixtures.app("agenda", [.systemSmall]), try BoardFixtures.app("bike"),
                                   try BoardFixtures.app("clock", [.accessoryCircular], widgetOnly: true)],
                        shortcuts: [AppShortcut(id: "spotify", name: "Spotify", target: .url("spotify://"))])
    }

    @Test func eachItemShowsOnceUnderNewRecentOrTheRest() throws {
        var board = BoardState()
        board.launched(.shortcut("spotify"))
        board.launched(.miniApp("bike"))
        board.unseen = ["bike"]
        let index = LibraryIndex(try items(), board: board)
        #expect(index.sections.map(\.title) == ["New", "Recently opened", "All other items"])
        #expect(index.sections.map { $0.items.map(\.name) } == [["Bike"], ["Spotify"], ["Agenda", "Clock"]])
        #expect(LibraryIndex(try items()).sections.map(\.title) == [nil])
        #expect(LibraryIndex([]).sections.isEmpty)
    }

    @Test func filtersAndSearchGiveOnePlainList() throws {
        var board = BoardState()
        board.unseen = ["bike"]
        func names(_ filter: LibraryFilter, _ query: String = "") throws -> [String] {
            let index = LibraryIndex(try items(), filter: filter, query: query, board: board)
            #expect(index.sections.allSatisfy { $0.title == nil })
            return index.items.map(\.name)
        }
        #expect(try names(.apps) == ["Agenda", "Bike"])
        #expect(try names(.widgets) == ["Agenda", "Clock"])
        #expect(try names(.shortcuts) == ["Spotify"])
        #expect(try names(.all, " spot ") == ["Spotify"])
        #expect(try names(.apps, "spot").isEmpty)
    }
}
