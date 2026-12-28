import Foundation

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
    case widgetOnly

    var errorDescription: String? {
        "Widgets can't be pinned. They are in the Widgets tab; you can also add them on the Home Screen or Lock Screen."
    }
}

/// What is pinned to the Library. It is stored as the two lists of the dock and the sidebar that earlier versions had,
/// so those can still read it; a new pin goes to the second one, which never had a limit.
struct AppPins: Codable, Equatable, Sendable {
    var dock: [PinRef] = []
    var sidebar: [PinRef] = []

    var library: [PinRef] {
        dock + sidebar.filter { !dock.contains($0) }
    }

    func isPinned(_ ref: PinRef) -> Bool {
        dock.contains(ref) || sidebar.contains(ref)
    }

    mutating func removeWidgetOnly(_ apps: [MiniAppManifest]) {
        for app in apps where app.isWidgetOnly {
            unpin(.miniApp(app.id))
        }
    }

    mutating func pin(_ ref: PinRef, miniApps: [MiniAppManifest] = []) throws(PinError) {
        if ref.kind == .miniApp, miniApps.contains(where: { $0.id == ref.id && $0.isWidgetOnly }) { throw .widgetOnly }
        guard !isPinned(ref) else { return }
        sidebar.append(ref)
    }

    mutating func unpin(_ ref: PinRef) {
        dock.removeAll { $0 == ref }
        sidebar.removeAll { $0 == ref }
    }
}

struct AppPinStore {
    static let key = "OrbitPins"
    static let firstPins = 4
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
        let pins = AppPins(dock: apps.filter { !$0.isWidgetOnly }.prefix(Self.firstPins).map { .miniApp($0.id) })
        save(pins)
        return pins
    }

    func save(_ pins: AppPins) {
        if let data = try? JSONEncoder().encode(pins) {
            defaults.set(data, forKey: Self.key)
        }
    }

    static let demo = AppPins(dock: [.miniApp("steps")], sidebar: [.miniApp("sleep")])
}
