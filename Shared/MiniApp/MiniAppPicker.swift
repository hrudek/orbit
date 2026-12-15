import Foundation

public enum MiniAppPicker {
    public static let placeholderID = "_orbit.no-mini-apps"

    public struct Option: Equatable, Sendable {
        public let id: String
        public let name: String
        public let symbol: String

        public init(id: String, name: String, symbol: String) {
            self.id = id
            self.name = name
            self.symbol = symbol
        }

        public init(_ manifest: MiniAppManifest) {
            self.init(id: manifest.id, name: manifest.name, symbol: manifest.symbol)
        }

        public var isPlaceholder: Bool { id == MiniAppPicker.placeholderID }
    }

    public static func candidates(_ manifests: [MiniAppManifest]) -> [MiniAppManifest] {
        manifests.filter { !$0.widgets.families.isEmpty }
    }

    public static func options(_ manifests: [MiniAppManifest], placeholderName: String) -> [Option] {
        let options = candidates(manifests).map(Option.init)
        return options.isEmpty ? [placeholder(named: placeholderName)] : options
    }

    public static func placeholder(named name: String) -> Option {
        Option(id: placeholderID, name: name, symbol: "iphone.and.arrow.forward")
    }

    public static func options(for ids: [String], in manifests: [MiniAppManifest], placeholderName: String) -> [Option] {
        let byID = Dictionary(candidates(manifests).map { ($0.id, Option($0)) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { id in
            id == placeholderID ? placeholder(named: placeholderName) : byID[id]
        }
    }

    public static func defaultOption(_ manifests: [MiniAppManifest], placeholderName: String) -> Option {
        defaultManifest(manifests).map(Option.init) ?? placeholder(named: placeholderName)
    }

    public static func defaultManifest(_ manifests: [MiniAppManifest]) -> MiniAppManifest? {
        candidates(manifests).first
    }

    public static func manifest(id: String?, in manifests: [MiniAppManifest]) -> MiniAppManifest? {
        guard let id, id != placeholderID else { return defaultManifest(manifests) }
        return candidates(manifests).first { $0.id == id }
    }
}
