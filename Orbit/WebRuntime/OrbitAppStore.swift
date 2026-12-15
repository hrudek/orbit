import Foundation

/// Where an installed Orbit app came from: one deployment of one Executor app.
struct OrbitInstall: Codable, Equatable, Sendable {
    var organization: String
    /// `app_<uuid>`; its UUID is the Orbit id.
    var executorAppID: String
    var slug: String
    /// The deployment (`dpl_…`) the package holds.
    var deploymentID: String
    var sourceCommit: String?
}

/// One installed deployment: its manifest (with `id` and `web.html`) and the files its page may load.
struct OrbitInstalledApp: Equatable, Sendable {
    var orbitID: String
    var install: OrbitInstall
    var manifest: MiniAppManifest
    var metadata: OrbitPackage.Metadata
    /// Served path (`/app.js`) → bytes and type.
    var publicFiles: [String: OrbitPackage.PublicFile]
}

/// Installed Orbit apps on the phone. Each deployment is one immutable file,
/// `OrbitApps/<orbitID>/<deploymentID>.pkg`; `OrbitApps/<orbitID>/current.json` names the live one.
///
/// An install validates the files, writes and reads back the package, saves the manifest to `MiniAppStore` and then
/// switches `current.json`. A failure at any step leaves the previous deployment live, and a repeat finishes it.
struct OrbitAppStore: Sendable {
    let directory: URL
    let manifests: MiniAppStore

    static var shared: OrbitAppStore {
        OrbitAppStore(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "OrbitApps", directoryHint: .isDirectory), manifests: .shared)
    }

    enum Failure: Error, Equatable {
        case invalidAppID(String)
        case invalidDeploymentID(String)
        case unreadablePackage(String)
    }

    private static let recordName = "current.json"
    private static let packageExtension = "pkg"

    /// Installs one deployment and makes it live. Installing the live deployment again only repairs its manifest.
    @discardableResult
    func install(_ files: [ExecutorSourceFile], as install: OrbitInstall) throws -> OrbitInstalledApp {
        let app = try stage(files, as: install)
        try activate(app)
        return app
    }

    /// Validates and writes the package file without making it live.
    func stage(_ files: [ExecutorSourceFile], as install: OrbitInstall) throws -> OrbitInstalledApp {
        guard let orbitID = OrbitPackage.orbitID(executorAppID: install.executorAppID) else {
            throw Failure.invalidAppID(install.executorAppID)
        }
        guard Self.isValidDeploymentID(install.deploymentID) else { throw Failure.invalidDeploymentID(install.deploymentID) }
        let assembled = try OrbitPackage.assemble(files, id: orbitID)
        let app = OrbitInstalledApp(orbitID: orbitID, install: install, manifest: assembled.manifest,
                                    metadata: assembled.metadata, publicFiles: assembled.publicFiles)
        let file = packageURL(orbitID, install.deploymentID)
        if let existing = try? read(file), existing == app { return app }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(StoredPackage(app)).write(to: file, options: .atomic)
        guard try read(file) == app else { throw Failure.unreadablePackage(file.lastPathComponent) }
        return app
    }

    /// Saves the manifest for widgets and the watch, switches `current.json`, then drops the other deployments.
    func activate(_ app: OrbitInstalledApp) throws {
        try manifests.save(app.manifest)
        let record = folder(app.orbitID).appending(path: Self.recordName, directoryHint: .notDirectory)
        try Self.encoder.encode(app.install).write(to: record, options: .atomic)
        let live = packageURL(app.orbitID, app.install.deploymentID).lastPathComponent
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder(app.orbitID).path)) ?? []
        for name in entries where name != Self.recordName && name != live {
            try? FileManager.default.removeItem(at: folder(app.orbitID).appending(path: name))
        }
    }

    /// The live deployment, or nil when none is installed or its files are unreadable.
    func current(_ orbitID: String) -> OrbitInstalledApp? {
        guard MiniAppValidator.isValidID(orbitID),
              let data = try? Data(contentsOf: folder(orbitID).appending(path: Self.recordName, directoryHint: .notDirectory)),
              let install = try? JSONDecoder().decode(OrbitInstall.self, from: data),
              Self.isValidDeploymentID(install.deploymentID),
              let app = try? read(packageURL(orbitID, install.deploymentID)),
              app.orbitID == orbitID, app.install == install else { return nil }
        return app
    }

    /// The Orbit ids with a live deployment.
    func installedIDs() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { current($0) != nil }.sorted()
    }

    func remove(_ orbitID: String) throws {
        guard MiniAppValidator.isValidID(orbitID) else { throw Failure.invalidAppID(orbitID) }
        if manifests.manifest(id: orbitID) != nil { try manifests.delete(id: orbitID) }
        if FileManager.default.fileExists(atPath: folder(orbitID).path) { try FileManager.default.removeItem(at: folder(orbitID)) }
    }

    /// Removes every installed app and its manifest.
    func wipeAll() throws {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where MiniAppValidator.isValidID(name) && manifests.manifest(id: name) != nil {
            try manifests.delete(id: name)
        }
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    static func isValidDeploymentID(_ id: String) -> Bool {
        (1...128).contains(id.count) && id.first != "." && id.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "_" || $0 == "-"
        }
    }

    private func folder(_ orbitID: String) -> URL {
        directory.appending(path: orbitID, directoryHint: .isDirectory)
    }

    private func packageURL(_ orbitID: String, _ deploymentID: String) -> URL {
        folder(orbitID).appending(path: "\(deploymentID).\(Self.packageExtension)", directoryHint: .notDirectory)
    }

    private func read(_ file: URL) throws -> OrbitInstalledApp {
        try JSONDecoder().decode(StoredPackage.self, from: Data(contentsOf: file)).app
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}

/// The `.pkg` file: JSON, file bytes as base64.
private struct StoredPackage: Codable {
    struct File: Codable {
        var mimeType: String
        var data: Data
    }

    var formatVersion = 1
    var orbitID: String
    var install: OrbitInstall
    var build: String?
    var publishID: String?
    var manifest: MiniAppManifest
    var files: [String: File]

    init(_ app: OrbitInstalledApp) {
        orbitID = app.orbitID
        install = app.install
        build = app.metadata.build
        publishID = app.metadata.publishID
        manifest = app.manifest
        files = app.publicFiles.mapValues { File(mimeType: $0.mimeType, data: $0.data) }
    }

    var app: OrbitInstalledApp {
        get throws {
            guard formatVersion == 1 else { throw OrbitAppStore.Failure.unreadablePackage("formatVersion \(formatVersion)") }
            return OrbitInstalledApp(orbitID: orbitID, install: install, manifest: manifest,
                                     metadata: OrbitPackage.Metadata(formatVersion: OrbitPackage.formatVersion, build: build, publishID: publishID),
                                     publicFiles: files.mapValues { OrbitPackage.PublicFile(data: $0.data, mimeType: $0.mimeType) })
        }
    }
}
