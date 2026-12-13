import Foundation
#if canImport(os)
import os
#endif
#if canImport(Glibc)
import Glibc
#endif

public enum OrbitLogLevel: String, Codable, CaseIterable, Comparable, Sendable {
    case debug, info, notice, error, fault

    public var title: String { rawValue.capitalized }

    private var rank: Int { Self.allCases.firstIndex(of: self)! }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// Where an entry came from. The app and its extensions write to the shared ring buffer; the
/// other sources are read or imported by the Logs screen.
public enum OrbitLogSource: String, Codable, CaseIterable, Sendable {
    case app, widgets, keyboard, osLog, metricKit, imported

    public var title: String {
        switch self {
        case .app: "Orbit app"
        case .widgets: "Widgets"
        case .keyboard: "Keyboard"
        case .osLog: "System log (this launch)"
        case .metricKit: "MetricKit"
        case .imported: "Imported files"
        }
    }
}

public struct OrbitLogEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var level: OrbitLogLevel
    public var source: OrbitLogSource
    public var subsystem: String
    public var category: String
    public var message: String
    /// Longer text shown in the detail view, e.g. a crash report summary.
    public var detail: String?
    /// The imported file the entry was read from.
    public var origin: String?

    public init(id: UUID = UUID(), date: Date, level: OrbitLogLevel, source: OrbitLogSource, subsystem: String = OrbitLog.subsystem,
                category: String, message: String, detail: String? = nil, origin: String? = nil) {
        self.id = id
        self.date = date
        self.level = level
        self.source = source
        self.subsystem = subsystem
        self.category = category
        self.message = message
        self.detail = detail
        self.origin = origin
    }
}

/// A JSON Lines file in the App Group that the app and its extensions append to. When it grows past
/// `maxBytes`, the oldest lines are dropped until it is at most three quarters of that. Writers in
/// one process serialize on a lock, writers in different processes on `flock` of a lock file.
public final class OrbitLogBuffer: @unchecked Sendable {
    public static let shared = OrbitLogBuffer(url: OrbitShared.containerURL.appending(path: "Logs/orbit-log.jsonl"))

    public let url: URL
    public let maxBytes: Int
    private let lock = NSLock()

    public init(url: URL, maxBytes: Int = 512 * 1024) {
        self.url = url
        self.maxBytes = maxBytes
    }

    public func append(_ entry: OrbitLogEntry) {
        guard var line = try? Self.encoder.encode(entry) else { return }
        line.append(0x0A)
        withFileLock {
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                guard let end = try? handle.seekToEnd() else { return }
                try? handle.write(contentsOf: line)
                if Int(end) + line.count > maxBytes { trim() }
            } else {
                try? line.write(to: url)
            }
        }
    }

    /// Entries oldest first; unreadable lines are skipped.
    public func entries() -> [OrbitLogEntry] {
        withFileLock {
            guard let data = try? Data(contentsOf: url) else { return [] }
            return data.split(separator: 0x0A).compactMap { try? Self.decoder.decode(OrbitLogEntry.self, from: Data($0)) }
        }
    }

    public func removeAll() {
        withFileLock { try? FileManager.default.removeItem(at: url) }
    }

    private func trim() {
        guard let data = try? Data(contentsOf: url) else { return }
        let target = maxBytes * 3 / 4
        var start = data.startIndex
        while data.endIndex - start > target, let newline = data[start...].firstIndex(of: 0x0A) {
            start = newline + 1
        }
        try? Data(data[start...]).write(to: url, options: .atomic)
    }

    private func withFileLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path + ".lock", O_CREAT | O_RDWR, 0o644)
        if descriptor >= 0 { flock(descriptor, LOCK_EX) }
        defer {
            if descriptor >= 0 {
                flock(descriptor, LOCK_UN)
                close(descriptor)
            }
        }
        return body()
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Writes to the shared ring buffer and to the unified log (visible in Console.app on a Mac).
public struct OrbitLog: Sendable {
    public static let subsystem = "dev.rudek.orbit"

    public var source: OrbitLogSource
    public var category: String
    var buffer: OrbitLogBuffer = .shared

    public init(source: OrbitLogSource, category: String) {
        self.source = source
        self.category = category
    }

    public func debug(_ message: String) { log(.debug, message) }
    public func info(_ message: String) { log(.info, message) }
    public func notice(_ message: String) { log(.notice, message) }
    public func error(_ message: String) { log(.error, message) }
    public func fault(_ message: String) { log(.fault, message) }

    public func log(_ level: OrbitLogLevel, _ message: String) {
        #if canImport(os)
        let logger = Logger(subsystem: Self.subsystem, category: category)
        switch level {
        case .debug: logger.debug("\(message, privacy: .public)")
        case .info: logger.info("\(message, privacy: .public)")
        case .notice: logger.notice("\(message, privacy: .public)")
        case .error: logger.error("\(message, privacy: .public)")
        case .fault: logger.fault("\(message, privacy: .public)")
        }
        #endif
        buffer.append(OrbitLogEntry(date: .now, level: level, source: source, category: category, message: message))
    }
}
