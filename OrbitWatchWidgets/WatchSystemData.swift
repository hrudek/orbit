import Foundation

enum WidgetSystemData {
    static func sources(of manifest: MiniAppManifest?) -> Set<SystemDataKey.Source> {
        []
    }

    /// The watch reads what the phone sent; an app's query values read as `query.…` (`forApp`).
    static func entries(for manifest: MiniAppManifest?, stored: DataSnapshot, at now: Date) async -> [(Date, DataSnapshot)] {
        [(now, manifest.map { stored.forApp($0.id) } ?? stored)]
    }
}
