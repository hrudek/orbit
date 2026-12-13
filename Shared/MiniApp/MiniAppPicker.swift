import Foundation

/// What the widget and complication configuration offers: the stored mini-apps that have a widget layout,
/// or, before any has been stored (on the watch: before the first sync with the phone), one placeholder
/// entry that says so, because an empty list leaves the picker spinning with nothing to choose.
public enum MiniAppPicker {
    /// The placeholder's id. Not a valid mini-app id (see `MiniAppValidator.isValidID`), so it never names one.
    public static let placeholderID = "_orbit.no-mini-apps"
    /// The mini-app a new widget shows when the person has not picked one.
    public static let preferredDefaultID = "steps"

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

    /// The mini-apps a widget can show, in store order.
    public static func candidates(_ manifests: [MiniAppManifest]) -> [MiniAppManifest] {
        manifests.filter { !$0.widgets.families.isEmpty }
    }

    /// The picker's entries: every candidate, or only the placeholder when there is none.
    public static func options(_ manifests: [MiniAppManifest], placeholderName: String) -> [Option] {
        let options = candidates(manifests).map(Option.init)
        return options.isEmpty ? [placeholder(named: placeholderName)] : options
    }

    public static func placeholder(named name: String) -> Option {
        Option(id: placeholderID, name: name, symbol: "iphone.and.arrow.forward")
    }

    /// The entries for these ids, in the order asked. The placeholder resolves too, so a widget configured
    /// with it before the first sync keeps a valid configuration.
    public static func options(for ids: [String], in manifests: [MiniAppManifest], placeholderName: String) -> [Option] {
        let byID = Dictionary(candidates(manifests).map { ($0.id, Option($0)) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { id in
            id == placeholderID ? placeholder(named: placeholderName) : byID[id]
        }
    }

    /// The preselected entry: Steps when it is there, else the first candidate, else the placeholder.
    public static func defaultOption(_ manifests: [MiniAppManifest], placeholderName: String) -> Option {
        defaultManifest(manifests).map(Option.init) ?? placeholder(named: placeholderName)
    }

    public static func defaultManifest(_ manifests: [MiniAppManifest]) -> MiniAppManifest? {
        let all = candidates(manifests)
        return all.first { $0.id == preferredDefaultID } ?? all.first
    }

    /// The mini-app a widget configured with `id` shows. No choice yet, or the placeholder, means the
    /// default, so a complication added before the first sync shows a mini-app once one arrives. An id that
    /// is gone from the store shows nothing (the widget says so).
    public static func manifest(id: String?, in manifests: [MiniAppManifest]) -> MiniAppManifest? {
        guard let id, id != placeholderID else { return defaultManifest(manifests) }
        return candidates(manifests).first { $0.id == id }
    }
}
