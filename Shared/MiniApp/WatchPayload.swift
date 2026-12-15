import Foundation

/// What the phone sends the watch app: every mini-app and the latest values. It travels as one
/// WatchConnectivity application context, which keeps only the newest and delivers it when the watch app runs.
public struct WatchPayload: Equatable, Sendable {
    /// WatchConnectivity rejects larger application contexts (`payloadTooLarge`); the exact limit is not documented.
    public static let byteLimit = 60_000

    public var miniApps: [MiniAppManifest]
    public var snapshot: DataSnapshot

    /// Web apps arrive without their page: the watch draws only `layout`, and the HTML would crowd out other apps.
    /// Web apps without a layout and widget-only items stay on the phone.
    public init(miniApps: [MiniAppManifest], snapshot: DataSnapshot) {
        self.miniApps = miniApps.filter { $0.formatVersion < MiniAppManifest.webFormatVersion || $0.layout != .empty }.map { app in
            var app = app
            app.web?.html = ""
            return app
        }
        self.snapshot = snapshot
    }

    /// Only the values the mini-apps read, and as many mini-apps (in order) as fit in `limit` bytes.
    /// Returns the names of the mini-apps left out.
    public func trimmed(toBytes limit: Int = byteLimit) -> (payload: WatchPayload, leftOut: [String]) {
        var apps = miniApps
        while true {
            let keys = Set(apps.flatMap(\.dataBindings))
            let payload = WatchPayload(miniApps: apps, snapshot: DataSnapshot(points: snapshot.points.filter { keys.contains($0.key) }))
            if apps.isEmpty || payload.byteCount <= limit {
                return (payload, miniApps.dropFirst(apps.count).map(\.name))
            }
            apps.removeLast()
        }
    }

    private var byteCount: Int {
        ((try? context()) ?? [:]).values.reduce(0) { total, value in
            total + ((value as? Data)?.count ?? (value as? [Data])?.reduce(0) { $0 + $1.count } ?? 0)
        }
    }

    /// Property-list values only, as WatchConnectivity requires.
    public func context() throws -> [String: Any] {
        ["miniApps": try miniApps.map { try $0.encoded() }, "snapshot": try SnapshotStore.encoder.encode(snapshot)]
    }

    /// Manifests that do not decode are left out.
    public init?(context: [String: Any]) {
        guard let apps = context["miniApps"] as? [Data], let values = context["snapshot"] as? Data,
              let snapshot = try? SnapshotStore.decoder.decode(DataSnapshot.self, from: values) else { return nil }
        self.init(miniApps: apps.compactMap { try? MiniAppManifest.decode($0) }, snapshot: snapshot)
    }
}
