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

/// The Dock and sidebar pins Orbit stored before it had a Board.
struct AppPins: Codable, Equatable, Sendable {
    static let key = "OrbitPins"

    var dock: [PinRef] = []
    var sidebar: [PinRef] = []

    /// The Dock pins, then the sidebar pins, each once; a pin that cannot be read is left out.
    static func favorites(in defaults: UserDefaults) -> [PinRef] {
        guard let data = defaults.data(forKey: key), let pins = try? JSONValue.decode(data) else { return [] }
        var seen = Set<PinRef>()
        return ["dock", "sidebar"].flatMap { pins[$0]?.array ?? [] }
            .compactMap { $0.string.flatMap(PinRef.init) }.filter { seen.insert($0).inserted }
    }
}
