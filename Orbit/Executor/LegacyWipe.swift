import Foundation

/// Orbit apps now come only from Executor (docs/plans/executor-native-apps.md): the mini-apps of earlier builds,
/// their history, sync state, deleted apps, pending builds and pins go once, before the model starts. Apps installed
/// from Executor and shortcut pins stay, so running it again changes nothing.
struct LegacyWipe {
    static let doneKey = "OrbitLegacyMiniAppsWiped"

    var miniApps: MiniAppStore
    var installed: OrbitAppStore
    var applicationSupport: URL
    var appGroup: URL
    var defaults: UserDefaults

    static var standard: LegacyWipe {
        LegacyWipe(miniApps: .shared, installed: .shared,
                   applicationSupport: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
                   appGroup: OrbitShared.containerURL, defaults: .standard)
    }

    /// Files of the old sync and history, relative to Application Support or the App Group container.
    static let applicationSupportItems = ["MiniAppHistory", "DeletedMiniApps.json", "builds.json"]
    static let appGroupItems = ["executor-sync.json"]

    /// Returns true when it wiped this time; false when it ran before.
    @discardableResult
    func run() -> Bool {
        guard !defaults.bool(forKey: Self.doneKey) else { return false }
        wipe()
        defaults.set(true, forKey: Self.doneKey)
        return true
    }

    /// Removes everything old; safe to repeat.
    func wipe() {
        let keep = Set(installed.installedIDs())
        for manifest in miniApps.all() where !keep.contains(manifest.id) {
            try? miniApps.delete(id: manifest.id)
        }
        for item in Self.applicationSupportItems {
            try? FileManager.default.removeItem(at: applicationSupport.appending(path: item))
        }
        for item in Self.appGroupItems {
            try? FileManager.default.removeItem(at: appGroup.appending(path: item))
        }
        let pinStore = AppPinStore(defaults: defaults)
        if defaults.data(forKey: AppPinStore.key) != nil {
            var pins = pinStore.load(migrating: [])
            for ref in pins.dock + pins.sidebar where ref.kind == .miniApp && !keep.contains(ref.id) {
                pins.remove(ref)
            }
            pinStore.save(pins)
        }
        for key in ["ExecutorPublishMiniApps"] {
            defaults.removeObject(forKey: key)
        }
    }
}
