import Foundation

/// What an export says about where the logs came from. No names, accounts or identifiers.
struct LogDeviceInfo: Sendable, Equatable {
    var model: String
    var system: String
    var appVersion: String
}

enum LogExportFormat: String, CaseIterable, Identifiable, Sendable {
    case text, json

    var id: Self { self }
    var title: String { self == .text ? "Plain text" : "JSON" }
    var fileExtension: String { self == .text ? "txt" : "json" }
}

/// Renders entries with a short header. Past `maxBytes` the oldest entries are dropped and the
/// header says how many; a single entry's detail is cut at `maxDetailCharacters`.
struct LogExport: Sendable {
    static let fileLimit = 2 * 1024 * 1024
    static let maxDetailCharacters = 20_000

    var entries: [OrbitLogEntry]
    var device: LogDeviceInfo
    var filterSummary: String
    var exportedAt: Date

    struct Rendered: Sendable {
        var data: Data
        var included: Int
        var omitted: Int

        var text: String { String(decoding: data, as: UTF8.self) }
    }

    func render(_ format: LogExportFormat, maxBytes: Int = fileLimit) -> Rendered {
        let chronological = entries.sorted { $0.date < $1.date }
        let pieces = chronological.map { format == .text ? Data(Self.line(for: $0).utf8) : Self.json(for: $0) }
        // Room for the header and the truncation note, which grow by a few digits at most.
        let reserve = header(format, included: entries.count, omitted: entries.count, maxBytes: maxBytes).count + 64
        var budget = maxBytes - reserve
        var kept = 0
        for piece in pieces.reversed() {
            let cost = piece.count + 2
            guard cost <= budget else { break }
            budget -= cost
            kept += 1
        }
        let omitted = pieces.count - kept
        let included = pieces.suffix(kept)
        var data = header(format, included: kept, omitted: omitted, maxBytes: maxBytes)
        switch format {
        case .text:
            data.append(Data(included.joined(separator: Data("\n".utf8))))
            data.append(Data("\n".utf8))
        case .json:
            data.append(Data(included.joined(separator: Data(",\n".utf8))))
            data.append(Data("\n]}\n".utf8))
        }
        return Rendered(data: data, included: kept, omitted: omitted)
    }

    func fileName(_ format: LogExportFormat) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "orbit-logs-\(formatter.string(from: exportedAt)).\(format.fileExtension)"
    }

    private func header(_ format: LogExportFormat, included: Int, omitted: Int, maxBytes: Int) -> Data {
        let note = omitted > 0 ? "\(omitted) older entries omitted to stay under \(ByteCountFormatter.string(fromByteCount: Int64(maxBytes), countStyle: .file))." : nil
        switch format {
        case .text:
            var lines = [
                "Orbit logs",
                "Device: \(device.model), \(device.system)",
                "App: Orbit \(device.appVersion)",
                "Exported: \(Self.timestamp(exportedAt))",
                "Filter: \(filterSummary)",
                "Entries: \(included)",
            ]
            if let note { lines.append("Truncated: \(note)") }
            return Data((lines + ["", ""]).joined(separator: "\n").utf8)
        case .json:
            var meta: [String: JSONValue] = [
                "app": "Orbit",
                "appVersion": .string(device.appVersion),
                "device": .string(device.model),
                "system": .string(device.system),
                "exported": .string(Self.timestamp(exportedAt)),
                "filter": .string(filterSummary),
                "entryCount": .int(included),
                "truncated": .bool(note != nil),
            ]
            if let note { meta["truncationNote"] = .string(note) }
            let encoded = (try? JSONValue.object(meta).encoded()) ?? Data("{}".utf8)
            return Data("{\"export\":".utf8) + encoded + Data(",\n\"entries\":[\n".utf8)
        }
    }

    static func line(for entry: OrbitLogEntry) -> String {
        var line = "\(timestamp(entry.date))  \(entry.level.rawValue.uppercased())  [\(entry.source.title)] \(entry.subsystem)/\(entry.category)  \(entry.message)"
        if let origin = entry.origin { line += "  (file: \(origin))" }
        if let detail = entry.detail {
            line += "\n" + clipped(detail).split(separator: "\n", omittingEmptySubsequences: false).map { "    \($0)" }.joined(separator: "\n")
        }
        return line
    }

    private static func json(for entry: OrbitLogEntry) -> Data {
        var object: [String: JSONValue] = [
            "time": .string(timestamp(entry.date)),
            "level": .string(entry.level.rawValue),
            "source": .string(entry.source.rawValue),
            "subsystem": .string(entry.subsystem),
            "category": .string(entry.category),
            "message": .string(entry.message),
        ]
        if let detail = entry.detail { object["detail"] = .string(clipped(detail)) }
        if let origin = entry.origin { object["file"] = .string(origin) }
        return (try? JSONValue.object(object).encoded()) ?? Data("{}".utf8)
    }

    private static func clipped(_ text: String) -> String {
        text.count > maxDetailCharacters ? String(text.prefix(maxDetailCharacters)) + "\n[detail cut]" : text
    }

    static func timestamp(_ date: Date) -> String {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
    }
}
