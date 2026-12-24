import Foundation

enum PinPlace: String, Codable, CaseIterable, Sendable {
    case dock
    case sidebar

    var title: String {
        switch self {
        case .dock: "Dock"
        case .sidebar: "Sidebar"
        }
    }

    func confirmation(_ name: String, pinned: Bool) -> String {
        pinned ? "Pinned “\(name)” to \(title)" : "Unpinned “\(name)” from \(title)"
    }
}

struct PinRef: Hashable, Codable, Sendable, CustomStringConvertible {
    enum Kind: String, Sendable {
        case miniApp = "miniapp"
        case shortcut
    }

    let kind: Kind
    let id: String

    static func miniApp(_ id: String) -> PinRef { PinRef(kind: .miniApp, id: id) }
    static func shortcut(_ id: String) -> PinRef { PinRef(kind: .shortcut, id: id) }

    var description: String { "\(kind.rawValue):\(id)" }

    init(kind: Kind, id: String) {
        self.kind = kind
        self.id = id
    }

    init?(_ text: String) {
        guard let colon = text.firstIndex(of: ":"), let kind = Kind(rawValue: String(text[..<colon])) else { return nil }
        let id = String(text[text.index(after: colon)...])
        guard !id.isEmpty else { return nil }
        self.init(kind: kind, id: id)
    }

    init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let ref = PinRef(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a pin: \(text)"))
        }
        self = ref
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

enum PinError: LocalizedError, Equatable {
    case dockFull
    case widgetOnly

    var errorDescription: String? {
        switch self {
        case .dockFull: "The Dock is full. Unpin an app first; it holds \(AppPins.dockLimit)."
        case .widgetOnly: "Widgets can't be pinned. Add them on the Home Screen or Lock Screen instead."
        }
    }
}

struct AppPins: Codable, Equatable, Sendable {
    static let dockLimit = 4

    var dock: [PinRef] = []
    var sidebar: [PinRef] = []

    func ids(_ place: PinPlace) -> [PinRef] {
        place == .dock ? dock : sidebar
    }

    func isPinned(_ ref: PinRef, to place: PinPlace) -> Bool {
        ids(place).contains(ref)
    }

    func miniApps(_ place: PinPlace, from apps: [MiniAppManifest]) -> [MiniAppManifest] {
        let byID = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids(place).compactMap { $0.kind == .miniApp ? byID[$0.id] : nil }.filter { !$0.isWidgetOnly }
    }

    mutating func removeWidgetOnly(_ apps: [MiniAppManifest]) {
        for app in apps where app.isWidgetOnly {
            remove(.miniApp(app.id))
        }
    }

    mutating func pin(_ ref: PinRef, to place: PinPlace, miniApps: [MiniAppManifest] = []) throws(PinError) {
        if ref.kind == .miniApp, miniApps.contains(where: { $0.id == ref.id && $0.isWidgetOnly }) { throw .widgetOnly }
        guard !isPinned(ref, to: place) else { return }
        switch place {
        case .dock:
            guard dock.count < Self.dockLimit else { throw .dockFull }
            dock.append(ref)
        case .sidebar:
            sidebar.append(ref)
        }
    }

    mutating func unpin(_ ref: PinRef, from place: PinPlace) {
        switch place {
        case .dock: dock.removeAll { $0 == ref }
        case .sidebar: sidebar.removeAll { $0 == ref }
        }
    }

    mutating func remove(_ ref: PinRef) {
        for place in PinPlace.allCases {
            unpin(ref, from: place)
        }
    }
}

struct AppPinStore {
    static let key = "OrbitPins"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(migrating apps: [MiniAppManifest]) -> AppPins {
        if let data = defaults.data(forKey: Self.key), let stored = try? JSONDecoder().decode(AppPins.self, from: data) {
            var pins = stored
            pins.removeWidgetOnly(apps)
            if pins != stored { save(pins) }
            return pins
        }
        let pins = AppPins(dock: apps.filter { !$0.isWidgetOnly }.prefix(AppPins.dockLimit).map { .miniApp($0.id) })
        save(pins)
        return pins
    }

    func save(_ pins: AppPins) {
        if let data = try? JSONEncoder().encode(pins) {
            defaults.set(data, forKey: Self.key)
        }
    }

    /// The Dock pins, then the sidebar pins, each once; a pin that cannot be read is left out.
    func legacyFavorites() -> [PinRef] {
        guard let data = defaults.data(forKey: Self.key), let pins = try? JSONValue.decode(data) else { return [] }
        var seen = Set<PinRef>()
        return ["dock", "sidebar"].flatMap { pins[$0]?.array ?? [] }
            .compactMap { $0.string.flatMap(PinRef.init) }.filter { seen.insert($0).inserted }
    }

    static let demo = AppPins(dock: [.miniApp("steps")], sidebar: [.miniApp("sleep")])
}
