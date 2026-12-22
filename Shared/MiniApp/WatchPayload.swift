import Foundation

public struct WatchPayload: Equatable, Sendable {
    public static let byteLimit = 60_000

    public var miniApps: [MiniAppManifest]
    public var snapshot: DataSnapshot

    public init(miniApps: [MiniAppManifest], snapshot: DataSnapshot) {
        self.miniApps = miniApps.filter { !$0.isWebApp || $0.layout != .empty }.map { app in
            var app = app
            app.web?.html = ""
            return app
        }
        self.snapshot = snapshot
    }

    public func trimmed(toBytes limit: Int = byteLimit) -> (payload: WatchPayload, leftOut: [String]) {
        var apps = miniApps
        while true {
            let keys = Set(apps.flatMap(\.dataBindings))
            let ids = Set(apps.map(\.id))
            let queries = Set(apps.filter { $0.queries != nil }.map(\.id))
            let payload = WatchPayload(miniApps: apps, snapshot: DataSnapshot(points: snapshot.points.filter {
                keys.contains($0.key) || MiniAppQueries.app(ofStoredKey: $0.key).map { queries.contains($0) } == true
                    || AppCalendarData.app(ofStoredKey: $0.key).map { ids.contains($0) } == true
            }))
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

    public func context() throws -> [String: Any] {
        ["miniApps": try miniApps.map { try $0.encoded() }, "snapshot": try SnapshotStore.encoder.encode(snapshot)]
    }

    public init?(context: [String: Any]) {
        guard let apps = context["miniApps"] as? [Data], let values = context["snapshot"] as? Data,
              let snapshot = try? SnapshotStore.decoder.decode(DataSnapshot.self, from: values) else { return nil }
        self.init(miniApps: apps.compactMap { try? MiniAppManifest.decode($0) }, snapshot: snapshot)
    }
}
