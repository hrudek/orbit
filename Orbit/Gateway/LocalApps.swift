import Foundation

/// The apps imported on this iPhone. They live next to the synced ones but have no deployment record.
struct LocalApps {
    static let prefix = "local-"

    var miniApps: MiniAppStore
    var deployments: OrbitAppStore

    static func isLocal(_ id: String) -> Bool {
        guard id.hasPrefix(prefix), let uuid = UUID(uuidString: String(id.dropFirst(prefix.count))) else { return false }
        return id == prefix + uuid.uuidString.lowercased()
    }

    static func makeID(existing: Set<String>) -> String {
        var id: String
        repeat { id = prefix + UUID().uuidString.lowercased() } while existing.contains(id)
        return id
    }

    func install(_ manifest: MiniAppManifest) throws -> MiniAppManifest {
        var app = manifest
        app.id = Self.makeID(existing: Set(miniApps.all().map(\.id)))
        if let issue = MiniAppValidator.issues(in: app).first {
            throw ManifestImportError(path: issue.path, reason: issue.message)
        }
        try miniApps.save(app)
        return app
    }

    func owns(_ id: String) -> Bool {
        Self.isLocal(id) && deployments.current(id) == nil
    }

    func delete(id: String) throws {
        guard owns(id) else { throw MiniAppFormatError.invalidID(id) }
        try miniApps.delete(id: id)
    }
}
