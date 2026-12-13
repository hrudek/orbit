import Foundation
import MetricKit
import Observation
import OSLog
import UIKit

/// A file the user imported: an `.ips` report, a sysdiagnose (archive or folder) or a text log.
/// Each lives in its own folder under Application Support/ImportedLogs.
struct ImportedLog: Identifiable, Hashable, Sendable {
    enum Kind: Sendable {
        case report, sysdiagnose, text
    }

    var id: String
    var url: URL
    var importedAt: Date

    var name: String { url.lastPathComponent }

    var kind: Kind { Self.kind(of: url) }

    static func kind(of url: URL) -> Kind {
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".ips") { return .report }
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        if isFolder || name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") || name.hasSuffix(".tar") { return .sysdiagnose }
        return .text
    }
}

@MainActor
@Observable
final class LogsModel {
    static let shared = LogsModel()

    private(set) var entries: [OrbitLogEntry] = []
    private(set) var imports: [ImportedLog] = []
    private(set) var isLoading = false
    private(set) var failure: String?
    let demoMode = UserDefaults.standard.bool(forKey: "OrbitDemoData")

    nonisolated static let textImportLimit = 256 * 1024
    nonisolated private static let osLogLimit = 2000

    nonisolated private static var importsFolder: URL {
        URL.applicationSupportDirectory.appending(path: "ImportedLogs", directoryHint: .isDirectory)
    }

    nonisolated static var metricKitFolder: URL {
        OrbitShared.containerURL.appending(path: "Logs/MetricKit", directoryHint: .isDirectory)
    }

    func reload() async {
        if demoMode {
            entries = DemoLogs.entries(now: .now)
            return
        }
        isLoading = true
        defer { isLoading = false }
        let (entries, imports) = await Task.detached(priority: .userInitiated) {
            let imports = Self.storedImports()
            let buffer = OrbitLogBuffer.shared.entries()
            let merged = LogMerge.merge(buffer: buffer, osLog: Self.currentProcessEntries())
            return (merged + Self.metricKitEntries() + imports.flatMap(Self.entries(for:)), imports)
        }.value
        self.entries = entries
        self.imports = imports
    }

    func importFiles(_ urls: [URL]) async {
        failure = nil
        var problems: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let folder = Self.importsFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let copy = folder.appending(path: url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                if ImportedLog.kind(of: copy) == .report {
                    _ = try IPSReport(data: Data(contentsOf: copy))
                }
            } catch {
                problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !problems.isEmpty {
            failure = "Some files could not be imported.\n" + problems.joined(separator: "\n")
            OrbitLog(source: .app, category: "logs").error(failure!)
        }
        await reload()
    }

    func remove(_ item: ImportedLog) async {
        try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent())
        await reload()
    }

    /// Empties the shared buffer of the app and its extensions; imports and MetricKit stay.
    func clearBuffer() async {
        OrbitLogBuffer.shared.removeAll()
        await reload()
    }

    func dismissFailure() {
        failure = nil
    }

    func importedLog(named name: String?) -> ImportedLog? {
        imports.first { $0.name == name }
    }

    var deviceInfo: LogDeviceInfo {
        LogDeviceInfo(model: Self.modelIdentifier, system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
                      appVersion: Bundle.main.marketingVersion)
    }

    /// `iPhone18,1`; the simulator reports the model it simulates.
    private static var modelIdentifier: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated + " (Simulator)" }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
    }

    // MARK: Sources

    /// The unified log of this process since launch. iOS offers no wider scope to apps.
    nonisolated private static func currentProcessEntries() -> [OrbitLogEntry] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let all = try? store.getEntries() else { return [] }
        var entries: [OrbitLogEntry] = []
        for case let log as OSLogEntryLog in all {
            entries.append(OrbitLogEntry(date: log.date, level: level(log.level), source: .osLog, subsystem: log.subsystem,
                                         category: log.category, message: log.composedMessage))
        }
        return Array(entries.suffix(osLogLimit))
    }

    nonisolated private static func level(_ level: OSLogEntryLog.Level) -> OrbitLogLevel {
        switch level {
        case .debug: .debug
        case .notice: .notice
        case .error: .error
        case .fault: .fault
        default: .info
        }
    }

    nonisolated private static func metricKitEntries() -> [OrbitLogEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: metricKitFolder, includingPropertiesForKeys: nil)) ?? []
        return files.flatMap { file -> [OrbitLogEntry] in
            guard let seconds = Double(file.deletingPathExtension().lastPathComponent),
                  let payload = try? JSONValue.decode(Data(contentsOf: file)) else { return [] }
            return MetricKitDiagnostics.entries(payload: payload, date: Date(timeIntervalSince1970: seconds))
        }
    }

    nonisolated private static func storedImports() -> [ImportedLog] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: importsFolder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return folders.compactMap { folder -> ImportedLog? in
            guard let file = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first else { return nil }
            let date = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return ImportedLog(id: folder.lastPathComponent, url: file, importedAt: date)
        }.sorted { $0.importedAt > $1.importedAt }
    }

    nonisolated private static func entries(for item: ImportedLog) -> [OrbitLogEntry] {
        switch item.kind {
        case .report:
            guard let report = try? IPSReport(data: Data(contentsOf: item.url)) else { return [] }
            return [report.entry(fileName: item.name, importedAt: item.importedAt)]
        case .sysdiagnose:
            return [OrbitLogEntry(date: item.importedAt, level: .notice, source: .imported, subsystem: "sysdiagnose", category: "Sysdiagnose",
                                  message: "Sysdiagnose \(item.name) imported. Open it under Imported files to browse its logs.", origin: item.name)]
        case .text:
            let handle = try? FileHandle(forReadingFrom: item.url)
            let data = (try? handle?.read(upToCount: textImportLimit)) ?? Data()
            try? handle?.close()
            return [OrbitLogEntry(date: item.importedAt, level: .info, source: .imported, subsystem: "file", category: "Text log",
                                  message: "Text log \(item.name)", detail: String(decoding: data, as: UTF8.self), origin: item.name)]
        }
    }
}

/// Stores Orbit's MetricKit diagnostics (crashes, hangs, CPU and disk-write exceptions) in the App
/// Group as they arrive, at most once a day and only for Orbit itself.
final class MetricKitCollector: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = MetricKitCollector()

    func start() {
        MXMetricManager.shared.add(self)
        store(MXMetricManager.shared.pastDiagnosticPayloads)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        store(payloads)
    }

    private func store(_ payloads: [MXDiagnosticPayload]) {
        let folder = LogsModel.metricKitFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for payload in payloads {
            let file = folder.appending(path: "\(Int(payload.timeStampEnd.timeIntervalSince1970)).json")
            guard !FileManager.default.fileExists(atPath: file.path) else { continue }
            try? payload.jsonRepresentation().write(to: file, options: .atomic)
        }
    }
}
