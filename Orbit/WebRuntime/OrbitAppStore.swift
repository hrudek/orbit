import Foundation

struct OrbitInstall: Codable, Equatable, Sendable {
    var organization: String
    var executorAppID: String
    var slug: String
    var deploymentID: String
    var sourceCommit: String?
}

struct OrbitInstalledApp: Equatable, Sendable {
    var orbitID: String
    var install: OrbitInstall
    var manifest: MiniAppManifest
    var metadata: OrbitPackage.Metadata
    var publicFiles: [String: OrbitPackage.PublicFile]
}

struct OrbitStagedApp: Equatable, Sendable {
    var app: OrbitInstalledApp
    var packageName: String
}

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

    private struct Record: Codable, Equatable {
        var install: OrbitInstall
        var package: String
    }

    private static let recordName = "current.json"
    private static let packageExtension = "pkg"
    private static let lock = NSRecursiveLock()

    private func locked<Value>(_ body: () throws -> Value) rethrows -> Value {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return try body()
    }

    @discardableResult
    func install(_ files: [ExecutorSourceFile], as install: OrbitInstall) throws -> OrbitInstalledApp {
        try locked {
            let staged = try stage(files, as: install)
            try activate(staged)
            return staged.app
        }
    }

    func stage(_ files: [ExecutorSourceFile], as install: OrbitInstall) throws -> OrbitStagedApp {
        guard let orbitID = OrbitPackage.orbitID(executorAppID: install.executorAppID) else {
            throw Failure.invalidAppID(install.executorAppID)
        }
        guard Self.isValidDeploymentID(install.deploymentID) else { throw Failure.invalidDeploymentID(install.deploymentID) }
        let assembled = try OrbitPackage.assemble(files, id: orbitID)
        let app = OrbitInstalledApp(orbitID: orbitID, install: install, manifest: assembled.manifest,
                                    metadata: assembled.metadata, publicFiles: assembled.publicFiles)
        let data = try Self.encoder.encode(StoredPackage(app))
        let name = "\(install.deploymentID)-\(Self.hash(data)).\(Self.packageExtension)"
        return try locked {
            let file = folder(orbitID).appending(path: name, directoryHint: .notDirectory)
            if (try? read(file)) == app { return OrbitStagedApp(app: app, packageName: name) }
            try FileManager.default.createDirectory(at: folder(orbitID), withIntermediateDirectories: true)
            let temp = folder(orbitID).appending(path: ".\(UUID().uuidString).tmp", directoryHint: .notDirectory)
            try data.write(to: temp)
            defer { try? FileManager.default.removeItem(at: temp) }
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            try FileManager.default.moveItem(at: temp, to: file)
            guard try read(file) == app else { throw Failure.unreadablePackage(name) }
            return OrbitStagedApp(app: app, packageName: name)
        }
    }

    func activate(_ staged: OrbitStagedApp) throws {
        try locked {
            try writeRecord(staged)
            try manifests.save(staged.app.manifest)
            removeUnreferenced(staged.app.orbitID, keeping: staged.packageName)
        }
    }

    func writeRecord(_ staged: OrbitStagedApp) throws {
        try locked {
            let record = Record(install: staged.app.install, package: staged.packageName)
            try Self.encoder.encode(record).write(to: recordURL(staged.app.orbitID), options: .atomic)
        }
    }

    func reconcile() {
        locked {
            for id in folders() {
                guard let (record, app) = live(id) else { continue }
                if manifests.manifest(id: id) != app.manifest { try? manifests.save(app.manifest) }
                removeUnreferenced(id, keeping: record.package)
            }
        }
    }

    func current(_ orbitID: String) -> OrbitInstalledApp? {
        locked { live(orbitID)?.app }
    }

    func installedIDs() -> [String] {
        locked { folders().filter { live($0) != nil }.sorted() }
    }

    func remove(_ orbitID: String) throws {
        guard MiniAppValidator.isValidID(orbitID) else { throw Failure.invalidAppID(orbitID) }
        try locked {
            if manifests.manifest(id: orbitID) != nil { try manifests.delete(id: orbitID) }
            if FileManager.default.fileExists(atPath: folder(orbitID).path) { try FileManager.default.removeItem(at: folder(orbitID)) }
        }
    }

    func wipeAll() throws {
        try locked {
            for name in folders() where manifests.manifest(id: name) != nil {
                try manifests.delete(id: name)
            }
            if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        }
    }

    static func isValidDeploymentID(_ id: String) -> Bool {
        (1...128).contains(id.count) && id.first != "." && id.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "_" || $0 == "-"
        }
    }

    private func live(_ orbitID: String) -> (record: Record, app: OrbitInstalledApp)? {
        guard MiniAppValidator.isValidID(orbitID),
              let data = try? Data(contentsOf: recordURL(orbitID)),
              let record = try? JSONDecoder().decode(Record.self, from: data),
              Self.isValidDeploymentID(record.install.deploymentID),
              record.package.hasPrefix(record.install.deploymentID + "-"), !record.package.contains("/"),
              let app = try? read(folder(orbitID).appending(path: record.package, directoryHint: .notDirectory)),
              app.orbitID == orbitID, app.install == record.install else { return nil }
        return (record, app)
    }

    private func removeUnreferenced(_ orbitID: String, keeping package: String) {
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder(orbitID).path)) ?? []
        for name in entries where name != Self.recordName && name != package {
            try? FileManager.default.removeItem(at: folder(orbitID).appending(path: name))
        }
    }

    private func folders() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter(MiniAppValidator.isValidID)
    }

    private func folder(_ orbitID: String) -> URL {
        directory.appending(path: orbitID, directoryHint: .isDirectory)
    }

    private func recordURL(_ orbitID: String) -> URL {
        folder(orbitID).appending(path: Self.recordName, directoryHint: .notDirectory)
    }

    private func read(_ file: URL) throws -> OrbitInstalledApp {
        try JSONDecoder().decode(StoredPackage.self, from: Data(contentsOf: file)).app
    }

    private static func hash(_ data: Data) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(format: "%016llx", hash)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}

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
