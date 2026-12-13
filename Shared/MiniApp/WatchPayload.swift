import Foundation

/// What the phone sends the watch app: every mini-app and the latest values. It travels as one
/// WatchConnectivity application context, which keeps only the newest and delivers it when the watch app runs.
public struct WatchPayload: Equatable, Sendable {
    public var miniApps: [MiniAppManifest]
    public var snapshot: DataSnapshot

    public init(miniApps: [MiniAppManifest], snapshot: DataSnapshot) {
        self.miniApps = miniApps
        self.snapshot = snapshot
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
