import Foundation

enum LogTimeRange: String, CaseIterable, Identifiable, Sendable {
    case lastHour, last24Hours, last7Days, all

    var id: Self { self }

    var title: String {
        switch self {
        case .lastHour: "Last hour"
        case .last24Hours: "Last 24 hours"
        case .last7Days: "Last 7 days"
        case .all: "All time"
        }
    }

    func start(before now: Date) -> Date? {
        switch self {
        case .lastHour: now.addingTimeInterval(-3600)
        case .last24Hours: now.addingTimeInterval(-86_400)
        case .last7Days: now.addingTimeInterval(-7 * 86_400)
        case .all: nil
        }
    }
}

struct LogFilter: Equatable, Sendable {
    var minimumLevel: OrbitLogLevel = .debug
    var sources: Set<OrbitLogSource> = Set(OrbitLogSource.allCases)
    var timeRange: LogTimeRange = .all
    var text = ""

    var isDefault: Bool { self == LogFilter() }

    func matches(_ entry: OrbitLogEntry, now: Date) -> Bool {
        guard entry.level >= minimumLevel, sources.contains(entry.source) else { return false }
        if let start = timeRange.start(before: now), entry.date < start { return false }
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [entry.message, entry.category, entry.subsystem, entry.detail ?? "", entry.origin ?? ""]
            .contains { $0.localizedStandardContains(query) }
    }

    func apply(to entries: [OrbitLogEntry], now: Date) -> [OrbitLogEntry] {
        entries.filter { matches($0, now: now) }.sorted { $0.date > $1.date }
    }

    var summary: String {
        var parts: [String] = []
        if minimumLevel != .debug { parts.append("level ≥ \(minimumLevel.title)") }
        if sources != Set(OrbitLogSource.allCases) {
            parts.append("sources: " + OrbitLogSource.allCases.filter(sources.contains).map(\.title).joined(separator: ", "))
        }
        if timeRange != .all { parts.append(timeRange.title.lowercased()) }
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty { parts.append("text \"\(query)\"") }
        return parts.isEmpty ? "none" : parts.joined(separator: "; ")
    }
}

enum LogMerge {
    static func merge(buffer: [OrbitLogEntry], osLog: [OrbitLogEntry]) -> [OrbitLogEntry] {
        let written = Set(buffer.map { key($0.message, $0.date) })
        return buffer + osLog.filter { entry in
            entry.subsystem != OrbitLog.subsystem
                || !(-1...1).contains { written.contains(key(entry.message, entry.date.addingTimeInterval(Double($0)))) }
        }
    }

    private static func key(_ message: String, _ date: Date) -> String {
        "\(Int(date.timeIntervalSince1970.rounded(.down)))|\(message)"
    }
}
