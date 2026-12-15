import Foundation

enum WidgetSystemData {
    static func sources(of manifest: MiniAppManifest?) -> Set<SystemDataKey.Source> {
        []
    }

    static func entries(for sources: Set<SystemDataKey.Source>, stored: DataSnapshot, at now: Date) async -> [(Date, DataSnapshot)] {
        [(now, stored)]
    }
}
