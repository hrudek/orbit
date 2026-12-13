import Foundation

/// The complication's stand-in for the iPhone widget's `WidgetSystemData`: on the watch, calendar, weather
/// and the other system keys are the phone's last values, which the watch app stores after each sync.
enum WidgetSystemData {
    static func sources(of manifest: MiniAppManifest?) -> Set<SystemDataKey.Source> {
        []
    }

    static func entries(for sources: Set<SystemDataKey.Source>, stored: DataSnapshot, at now: Date) async -> [(Date, DataSnapshot)] {
        [(now, stored)]
    }
}
