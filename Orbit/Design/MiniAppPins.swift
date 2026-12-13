import Foundation

/// Where a mini-app can be pinned: the dock (E) and orbit arc (F) on home, or the sidebar and drawer.
enum PinPlace: String, Codable, CaseIterable, Sendable {
    case dock
    case sidebar

    var title: String {
        switch self {
        case .dock: "Dock"
        case .sidebar: "Sidebar"
        }
    }
}

enum PinError: LocalizedError, Equatable {
    case dockFull

    var errorDescription: String? {
        switch self {
        case .dockFull: "The Dock is full. Unpin a mini-app first; it holds \(MiniAppPins.dockLimit)."
        }
    }
}

/// Two ordered id lists, one per place, in pin order. Mini-apps are not pinned on their own; a pin whose
/// mini-app is missing (deleted elsewhere, not synced yet) stays but isn't shown.
struct MiniAppPins: Codable, Equatable, Sendable {
    /// What the dock and the arc fit.
    static let dockLimit = 4

    var dock: [String] = []
    var sidebar: [String] = []

    func ids(_ place: PinPlace) -> [String] {
        place == .dock ? dock : sidebar
    }

    func isPinned(_ id: String, to place: PinPlace) -> Bool {
        ids(place).contains(id)
    }

    /// The pinned mini-apps that exist, in pin order.
    func apps(_ place: PinPlace, from apps: [MiniAppManifest]) -> [MiniAppManifest] {
        let byID = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids(place).compactMap { byID[$0] }
    }

    /// Appends the mini-app; pinning it again changes nothing. A full dock refuses.
    mutating func pin(_ id: String, to place: PinPlace) throws(PinError) {
        guard !isPinned(id, to: place) else { return }
        switch place {
        case .dock:
            guard dock.count < Self.dockLimit else { throw .dockFull }
            dock.append(id)
        case .sidebar:
            sidebar.append(id)
        }
    }

    mutating func unpin(_ id: String, from place: PinPlace) {
        switch place {
        case .dock: dock.removeAll { $0 == id }
        case .sidebar: sidebar.removeAll { $0 == id }
        }
    }

    /// A deleted mini-app leaves both places.
    mutating func remove(_ id: String) {
        for place in PinPlace.allCases {
            unpin(id, from: place)
        }
    }

    mutating func move(in place: PinPlace, fromOffsets source: IndexSet, toOffset destination: Int) {
        var ids = ids(place)
        let moving = source.sorted().map { ids[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) {
            ids.remove(at: index)
        }
        ids.insert(contentsOf: moving, at: destination - before)
        switch place {
        case .dock: dock = ids
        case .sidebar: sidebar = ids
        }
    }
}

/// Keeps the pins in UserDefaults (this phone only, like the design and wallpaper).
struct MiniAppPinStore {
    static let key = "OrbitPins"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The saved pins. The first run with pins keeps home as it was: the mini-apps the dock showed (the first
    /// ones) become dock pins, and the sidebar starts empty.
    func load(migrating apps: [MiniAppManifest]) -> MiniAppPins {
        if let data = defaults.data(forKey: Self.key), let pins = try? JSONDecoder().decode(MiniAppPins.self, from: data) {
            return pins
        }
        let pins = MiniAppPins(dock: Array(apps.prefix(MiniAppPins.dockLimit).map(\.id)))
        save(pins)
        return pins
    }

    func save(_ pins: MiniAppPins) {
        if let data = try? JSONEncoder().encode(pins) {
            defaults.set(data, forKey: Self.key)
        }
    }

    /// Screenshots and demos: Steps on the dock, Sleep in the sidebar.
    static let demo = MiniAppPins(dock: ["steps"], sidebar: ["sleep"])
}
