import Foundation

public struct WatchPayload: Equatable, Sendable {
    public static let byteLimit = 60_000

    public var miniApps: [MiniAppManifest]
    public var snapshot: DataSnapshot

    public init(miniApps: [MiniAppManifest], snapshot: DataSnapshot) {
        self.miniApps = miniApps.filter { !$0.isWebApp || $0.layout != .empty }.map { app in
            var app = app
            app.web?.html = ""
            app.widgets = app.widgets.forWatch
            return app
        }
        self.snapshot = snapshot
    }

    /// The payload with the values its apps read. While it is over the limit, the app that takes the most bytes is
    /// left out, so a large app does not keep the others off the watch.
    public func trimmed(toBytes limit: Int = byteLimit) -> (payload: WatchPayload, leftOut: [String]) {
        var payload = withOwnValues
        guard payload.byteCount > limit else { return (payload, []) }
        let sizes = miniApps.map { WatchPayload(miniApps: [$0], snapshot: snapshot).withOwnValues.byteCount }
        var kept = Array(miniApps.indices)
        while payload.byteCount > limit, let largest = kept.max(by: { (sizes[$0], $0) < (sizes[$1], $1) }) {
            kept.removeAll { $0 == largest }
            payload = WatchPayload(miniApps: kept.map { miniApps[$0] }, snapshot: snapshot).withOwnValues
        }
        return (payload, miniApps.indices.filter { !kept.contains($0) }.map { miniApps[$0].name })
    }

    private var withOwnValues: WatchPayload {
        let keys = Set(miniApps.flatMap(\.dataBindings))
        let ids = Set(miniApps.map(\.id))
        let queries = Set(miniApps.filter { $0.queries != nil }.map(\.id))
        return WatchPayload(miniApps: miniApps, snapshot: DataSnapshot(points: snapshot.points.filter {
            keys.contains($0.key) || MiniAppQueries.app(ofStoredKey: $0.key).map { queries.contains($0) } == true
                || AppCalendarData.app(ofStoredKey: $0.key).map { ids.contains($0) } == true
        }))
    }

    var byteCount: Int {
        ((try? context()) ?? [:]).values.reduce(0) { total, value in
            total + ((value as? Data)?.count ?? (value as? [Data])?.reduce(0) { $0 + $1.count } ?? 0)
        }
    }

    public func context() throws -> [String: Any] {
        ["miniApps": try miniApps.map { try $0.encoded(pretty: false) }, "snapshot": try SnapshotStore.encoder.encode(snapshot)]
    }

    public init?(context: [String: Any]) {
        guard let apps = context["miniApps"] as? [Data], let values = context["snapshot"] as? Data,
              let snapshot = try? SnapshotStore.decoder.decode(DataSnapshot.self, from: values) else { return nil }
        self.init(miniApps: apps.compactMap { try? MiniAppManifest.decode($0) }, snapshot: snapshot)
    }
}

private extension MiniAppWidgets {
    /// The accessory families, the only ones watchOS has. An app without any stays in the complication picker and
    /// draws its symbol there, because Watch apps offer every app that has a family: an empty one stands in.
    var forWatch: MiniAppWidgets {
        let watch = MiniAppWidgets(accessoryCircular: accessoryCircular, accessoryRectangular: accessoryRectangular,
                                   accessoryInline: accessoryInline)
        guard watch.families.isEmpty, !families.isEmpty else { return watch }
        return MiniAppWidgets(systemSmall: MiniAppNode(content: .spacer(MiniAppNode.Spacer())))
    }
}
