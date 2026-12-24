import Foundation

struct BoardTile: Codable, Hashable, Identifiable, Sendable {
    var appID: String
    var family: MiniAppWidgetFamily

    var id: String { appID }
}

extension MiniAppWidgetFamily {
    var title: String {
        switch self {
        case .systemSmall: "Small"
        case .systemMedium: "Medium"
        case .systemLarge: "Large"
        case .systemExtraLargePortrait: "Extra large"
        case .accessoryCircular: "Lock Screen circular"
        case .accessoryRectangular: "Lock Screen rectangular"
        case .accessoryInline: "Lock Screen inline"
        }
    }
}

extension MiniAppManifest {
    static let boardFamilies: [MiniAppWidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]

    var boardFamilies: [MiniAppWidgetFamily] {
        Self.boardFamilies.filter { widgets[$0] != nil }
    }

    func boardFamily(first: Bool) -> MiniAppWidgetFamily? {
        let order: [MiniAppWidgetFamily] = first ? [.systemMedium, .systemSmall, .systemLarge] : Self.boardFamilies
        return order.first(where: boardFamilies.contains)
    }
}

struct BoardState: Codable, Equatable, Sendable {
    static let recentLimit = 3
    static let automaticTiles = 3
    static let quickAccessLimit = 4

    var favorites: [PinRef] = []
    var tiles: [BoardTile] = []
    var automatic = true
    var recent: [PinRef] = []
    var unseen: [String] = []

    init(favorites: [PinRef] = [], apps: [MiniAppManifest] = []) {
        self.favorites = favorites
        reconcile(with: apps)
    }

    mutating func reconcile(with apps: [MiniAppManifest]) {
        let byID = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        favorites = favorites.filter { $0.kind != .miniApp || byID[$0.id]?.isWidgetOnly != true }
        tiles = tiles.enumerated().compactMap { index, tile in
            guard let app = byID[tile.appID] else { return automatic ? nil : tile }
            if app.boardFamilies.contains(tile.family) { return tile }
            return app.boardFamily(first: index == 0).map { BoardTile(appID: tile.appID, family: $0) }
        }
        if automatic { fillTiles(from: apps) }
    }

    mutating func catalogChanged(from old: [MiniAppManifest], to new: [MiniAppManifest]) {
        let before = Set(old.map(\.id)), after = Set(new.map(\.id))
        for id in before.subtracting(after) { remove(.miniApp(id)) }
        unseen += new.map(\.id).filter { !before.contains($0) && !unseen.contains($0) }
        reconcile(with: new)
    }

    mutating func useAutomaticLayout(for apps: [MiniAppManifest]) {
        automatic = true
        tiles = []
        fillTiles(from: apps)
    }

    private mutating func fillTiles(from apps: [MiniAppManifest]) {
        let sorted = LauncherApp.all(miniApps: apps, shortcuts: []).compactMap(\.miniApp)
        let pinned = favorites.compactMap { ref in ref.kind == .miniApp ? sorted.first { $0.id == ref.id } : nil }
        let candidates = pinned + sorted.filter(\.isWidgetOnly) + sorted.filter { !$0.isWidgetOnly }
        for app in candidates where tiles.count < Self.automaticTiles && !tiles.contains(where: { $0.appID == app.id }) {
            guard let family = app.boardFamily(first: tiles.isEmpty) else { continue }
            tiles.append(BoardTile(appID: app.id, family: family))
        }
    }

    mutating func setFavorite(_ ref: PinRef, _ on: Bool) {
        favorites.removeAll { $0 == ref }
        if on { favorites.append(ref) }
    }

    mutating func setTile(_ appID: String, family: MiniAppWidgetFamily?) {
        automatic = false
        let index = tiles.firstIndex { $0.appID == appID }
        switch (index, family) {
        case (let index?, let family?): tiles[index].family = family
        case (let index?, nil): tiles.remove(at: index)
        case (nil, let family?): tiles.append(BoardTile(appID: appID, family: family))
        case (nil, nil): break
        }
    }

    mutating func apply(_ draft: BoardState, items: [LauncherApp]) {
        let known = Set(items.map(\.ref))
        favorites = draft.favorites.filter(known.contains) + favorites.filter { !known.contains($0) }
        tiles = draft.tiles.filter { known.contains(.miniApp($0.appID)) } + tiles.filter { !known.contains(.miniApp($0.appID)) }
        automatic = draft.automatic
        reconcile(with: items.compactMap(\.miniApp))
    }

    mutating func remove(_ ref: PinRef) {
        favorites.removeAll { $0 == ref }
        recent.removeAll { $0 == ref }
        guard ref.kind == .miniApp else { return }
        tiles.removeAll { $0.appID == ref.id }
        unseen.removeAll { $0 == ref.id }
    }

    mutating func launched(_ ref: PinRef) {
        recent = Array(([ref] + recent.filter { $0 != ref }).prefix(Self.recentLimit))
        if ref.kind == .miniApp { seen(ref.id) }
    }

    mutating func seen(_ appID: String) {
        unseen.removeAll { $0 == appID }
    }
}

struct BoardContent: Equatable, Sendable {
    struct Tile: Identifiable, Equatable, Sendable {
        var app: MiniAppManifest
        var family: MiniAppWidgetFamily

        var id: String { app.id }
    }

    var launch: [LauncherApp]
    var launchesFavorites: Bool
    var tiles: [Tile]

    var isEmpty: Bool { launch.isEmpty && tiles.isEmpty }

    init(_ board: BoardState, items: [LauncherApp]) {
        let byRef = Dictionary(items.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        tiles = board.tiles.compactMap { tile in
            guard let app = byRef[.miniApp(tile.appID)]?.miniApp, app.boardFamilies.contains(tile.family) else { return nil }
            return Tile(app: app, family: tile.family)
        }
        launch = board.favorites.compactMap { byRef[$0] }.filter { !$0.isWidgetOnly }
        launchesFavorites = !launch.isEmpty
        if launch.isEmpty, board.automatic {
            let shown = Set(tiles.map(\.app.id))
            launch = Array(items.filter { item in !item.isWidgetOnly && !(item.miniApp.map { shown.contains($0.id) } ?? false) }
                .prefix(BoardState.quickAccessLimit))
        }
    }

    static func rows(_ tiles: [Tile], single: Bool) -> [[Tile]] {
        tiles.reduce(into: []) { rows, tile in
            if !single, tile.family == .systemSmall, let last = rows.last, last.count == 1, last[0].family == .systemSmall {
                rows[rows.count - 1].append(tile)
            } else {
                rows.append([tile])
            }
        }
    }
}

struct BoardStore {
    static let key = "OrbitBoard.v1"
    static let recoveryKey = "OrbitBoard.recovery.v1"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(apps: [MiniAppManifest]) -> BoardState {
        let data = defaults.data(forKey: Self.key)
        if let data, var stored = try? JSONDecoder().decode(BoardState.self, from: data) {
            stored.reconcile(with: apps)
            return stored
        }
        if let data { defaults.set(data, forKey: Self.recoveryKey) }
        let board = BoardState(favorites: AppPins.favorites(in: defaults), apps: apps)
        save(board)
        return board
    }

    static func demo(apps: [MiniAppManifest]) -> BoardState {
        var board = BoardState(favorites: [.miniApp("steps"), .miniApp("sleep")], apps: apps)
        let tiles = [BoardTile(appID: "steps", family: .systemMedium), BoardTile(appID: "sleep", family: .systemSmall),
                     BoardTile(appID: "water", family: .systemSmall)]
        let shown = tiles.filter { tile in apps.contains { $0.id == tile.appID && $0.boardFamilies.contains(tile.family) } }
        if shown.count == tiles.count { board.tiles = shown }
        return board
    }

    func save(_ board: BoardState) {
        if let data = try? JSONEncoder().encode(board) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
