import Foundation

/// Reads the JSON of an `MXDiagnosticPayload` (`jsonRepresentation()`): one entry per crash, hang,
/// CPU or disk-write exception and slow launch that iOS reported for Orbit.
enum MetricKitDiagnostics {
    private static let kinds: [(key: String, title: String, level: OrbitLogLevel)] = [
        ("crashDiagnostics", "Crash", .fault),
        ("hangDiagnostics", "Hang", .error),
        ("cpuExceptionDiagnostics", "CPU exception", .error),
        ("diskWriteExceptionDiagnostics", "Disk write exception", .error),
        ("appLaunchDiagnostics", "Slow launch", .notice),
    ]

    static func entries(payload: JSONValue, date: Date) -> [OrbitLogEntry] {
        kinds.flatMap { kind in
            (payload[kind.key]?.array ?? []).map { diagnostic in
                let meta = diagnostic["diagnosticMetaData"]?.object ?? [:]
                let headline = headline(kind.key, meta: meta)
                var lines = ["MetricKit \(kind.title.lowercased())"]
                lines += meta.keys.sorted().map { "\($0): \(text(meta[$0]!))" }
                let frames = attributedFrames(diagnostic["callStackTree"])
                if !frames.isEmpty {
                    lines.append("")
                    lines.append("Call stack (attributed thread):")
                    lines += frames.enumerated().map { "\($0.offset)  \($0.element)" }
                }
                return OrbitLogEntry(date: date, level: kind.level, source: .metricKit, category: kind.title,
                                     message: headline.map { "\(kind.title): \($0)" } ?? kind.title,
                                     detail: lines.joined(separator: "\n"))
            }
        }
    }

    private static func headline(_ key: String, meta: [String: JSONValue]) -> String? {
        switch key {
        case "crashDiagnostics":
            let parts = [meta["terminationReason"].map(text),
                         meta["exceptionType"].map { "exception type \(text($0))" },
                         meta["signal"].map { "signal \(text($0))" }].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        case "hangDiagnostics": return meta["hangDuration"].map(text)
        case "cpuExceptionDiagnostics": return meta["totalCPUTime"].map { "\(text($0)) CPU time" }
        case "diskWriteExceptionDiagnostics": return meta["writesCaused"].map { "\(text($0)) written" }
        case "appLaunchDiagnostics": return meta["launchDuration"].map(text)
        default: return nil
        }
    }

    private static func text(_ value: JSONValue) -> String {
        switch value {
        case .string(let string): string
        case .int(let int): String(int)
        case .double(let double): String(double)
        case .bool(let bool): String(bool)
        case .null: "null"
        case .array, .object: (try? String(decoding: value.encoded(), as: UTF8.self)) ?? ""
        }
    }

    /// The heaviest path through the attributed thread's tree: each frame's first sub-frame.
    private static func attributedFrames(_ tree: JSONValue?) -> [String] {
        let stacks = tree?["callStacks"]?.array ?? []
        guard let stack = stacks.first(where: { $0["threadAttributed"]?.bool == true }) ?? stacks.first else { return [] }
        var frames: [String] = []
        var frame = stack["callStackRootFrames"]?.array?.first
        while let current = frame, frames.count < IPSReport.maxFrames {
            let binary = current["binaryName"]?.string ?? "???"
            frames.append("\(binary)  + \(current["offsetIntoBinaryTextSegment"]?.int ?? 0)")
            frame = current["subFrames"]?.array?.first
        }
        return frames
    }
}
