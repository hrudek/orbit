import Foundation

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

    static let applicationSupportItems = ["MiniAppHistory", "DeletedMiniApps.json", "builds.json"]
    static let appGroupItems = ["executor-sync.json"]

    @discardableResult
    func run() -> Bool {
        guard !defaults.bool(forKey: Self.doneKey) else { return false }
        wipe()
        defaults.set(true, forKey: Self.doneKey)
        return true
    }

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
        if let data = defaults.data(forKey: AppPins.key), var pins = try? JSONDecoder().decode(AppPins.self, from: data) {
            pins.dock.removeAll { $0.kind == .miniApp && !keep.contains($0.id) }
            pins.sidebar.removeAll { $0.kind == .miniApp && !keep.contains($0.id) }
            defaults.set(try? JSONEncoder().encode(pins), forKey: AppPins.key)
        }
        for key in ["ExecutorPublishMiniApps"] {
            defaults.removeObject(forKey: key)
        }
    }
}
