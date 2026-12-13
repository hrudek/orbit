import Foundation

/// An `.ips` diagnostic report as iOS writes it under Analytics Data: one line of JSON metadata,
/// then the report body, which is JSON for crashes (bug type 309) and jetsam events and plain text
/// or several JSON lines for others. Only the parts needed for a readable summary are read.
struct IPSReport: Sendable {
    static let maxFrames = 20
    static let maxBodyPreview = 4000

    var bugType: String?
    var appName: String?
    var appVersion: String?
    var bundleID: String?
    var osVersion: String?
    var deviceModel: String?
    var timestamp: Date?
    var incidentID: String?
    var exception: String?
    var termination: String?
    var crashedThread: CrashedThread?
    /// The body when it is not a crash report, shortened to `maxBodyPreview` characters.
    var bodyPreview: String?

    struct CrashedThread: Sendable, Equatable {
        var index: Int
        var name: String?
        var frames: [String]
    }

    enum ParseError: Error, LocalizedError {
        case notIPS
        case tooLarge

        var errorDescription: String? {
            switch self {
            case .notIPS: "The file is not an .ips diagnostic report."
            case .tooLarge: "The file is too large for an .ips diagnostic report."
            }
        }
    }

    /// Real reports are well under a megabyte; anything far larger is not read into memory.
    static let maxFileBytes = 16 * 1024 * 1024

    init(url: URL) throws {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.maxFileBytes else { throw ParseError.tooLarge }
        try self.init(data: Data(contentsOf: url))
    }

    var kind: String {
        switch bugType {
        case "309", "109": "Crash"
        case "298": "Jetsam (memory pressure)"
        case "288": "Stackshot"
        case "211": "Analytics"
        case let type?: "Diagnostic report (type \(type))"
        case nil: "Diagnostic report"
        }
    }

    var isCrash: Bool { crashedThread != nil || exception != nil }

    init(data: Data) throws {
        let newline = data.firstIndex(of: 0x0A) ?? data.endIndex
        guard let header = try? JSONValue.decode(Data(data[data.startIndex..<newline])), header.object != nil else {
            throw ParseError.notIPS
        }
        let rest = newline < data.endIndex ? Data(data[(newline + 1)...]) : Data()
        let body = try? JSONValue.decode(rest)

        bugType = header["bug_type"]?.string ?? body?["bug_type"]?.string
        appName = header["app_name"]?.string ?? header["name"]?.string ?? body?["procName"]?.string
        appVersion = Self.version(short: header["app_version"]?.string ?? body?["bundleInfo"]?["CFBundleShortVersionString"]?.string,
                                  build: header["build_version"]?.string ?? body?["bundleInfo"]?["CFBundleVersion"]?.string)
        bundleID = header["bundleID"]?.string ?? body?["bundleInfo"]?["CFBundleIdentifier"]?.string
        osVersion = header["os_version"]?.string ?? Self.osVersion(body?["osVersion"])
        deviceModel = body?["modelCode"]?.string ?? header["modelCode"]?.string
        timestamp = (header["timestamp"]?.string ?? body?["captureTime"]?.string).flatMap(Self.date(from:))
        incidentID = header["incident_id"]?.string ?? body?["incident"]?.string

        if let body {
            exception = Self.exception(body["exception"])
            termination = Self.termination(body["termination"])
            crashedThread = Self.crashedThread(in: body)
        }
        if crashedThread == nil, exception == nil {
            let text = String(decoding: rest, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                bodyPreview = text.count > Self.maxBodyPreview ? String(text.prefix(Self.maxBodyPreview)) + "\n…" : text
            }
        }
    }

    var title: String {
        [appName, kind].compactMap { $0 }.joined(separator: " – ")
    }

    /// A readable summary for the detail view, exports and AI hand-off.
    var summary: String {
        var lines = ["\(kind) report"]
        func add(_ label: String, _ value: String?) {
            if let value, !value.isEmpty { lines.append("\(label): \(value)") }
        }
        add("App", appName)
        add("Bundle ID", bundleID)
        add("App version", appVersion)
        add("OS", osVersion)
        add("Device", deviceModel)
        add("Time", timestamp.map { $0.formatted(date: .abbreviated, time: .standard) })
        add("Incident", incidentID)
        add("Exception", exception)
        add("Termination", termination)
        if let thread = crashedThread {
            lines.append("")
            lines.append("Crashed thread \(thread.index)" + (thread.name.map { " (\($0))" } ?? "") + ":")
            lines += thread.frames.enumerated().map { "\($0.offset)  \($0.element)" }
        }
        if let bodyPreview {
            lines.append("")
            lines.append(bodyPreview)
        }
        return lines.joined(separator: "\n")
    }

    func entry(fileName: String, importedAt: Date) -> OrbitLogEntry {
        let message = [title, exception].compactMap { $0 }.joined(separator: ": ")
        return OrbitLogEntry(date: timestamp ?? importedAt, level: isCrash ? .fault : .notice, source: .imported,
                             subsystem: bundleID ?? "ips", category: kind, message: message, detail: summary, origin: fileName)
    }

    private static func version(short: String?, build: String?) -> String? {
        switch (short, build) {
        case (let short?, let build?) where short != build: "\(short) (\(build))"
        case (let short?, _): short
        case (nil, let build): build
        }
    }

    private static func osVersion(_ value: JSONValue?) -> String? {
        guard let train = value?["train"]?.string else { return nil }
        return value?["build"]?.string.map { "\(train) (\($0))" } ?? train
    }

    private static func exception(_ value: JSONValue?) -> String? {
        guard let value, let type = value["type"]?.string else { return nil }
        var text = type
        if let signal = value["signal"]?.string { text += " (\(signal))" }
        if let subtype = value["subtype"]?.string { text += " – \(subtype)" }
        if let codes = value["codes"]?.string { text += ", codes \(codes)" }
        return text
    }

    private static func termination(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        let parts = [value["namespace"]?.string, value["indicator"]?.string,
                     value["reasons"]?.array?.compactMap(\.string).joined(separator: "; ")]
        let text = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return text.isEmpty ? nil : text
    }

    private static func crashedThread(in body: JSONValue) -> CrashedThread? {
        guard let threads = body["threads"]?.array else { return nil }
        let index = body["faultingThread"]?.int ?? threads.firstIndex { $0["triggered"]?.bool == true }
        guard let index, threads.indices.contains(index) else { return nil }
        let thread = threads[index]
        let images = body["usedImages"]?.array ?? []
        let frames = (thread["frames"]?.array ?? []).prefix(maxFrames).map { frame -> String in
            let image = frame["imageIndex"]?.int.flatMap { images.indices.contains($0) ? images[$0]["name"]?.string : nil } ?? "???"
            if let symbol = frame["symbol"]?.string {
                return "\(image)  \(symbol)" + (frame["symbolLocation"]?.int.map { " + \($0)" } ?? "")
            }
            return "\(image)  + \(frame["imageOffset"]?.int ?? 0)"
        }
        return CrashedThread(index: index, name: thread["name"]?.string ?? thread["queue"]?.string, frames: frames)
    }

    /// `2026-12-12 10:15:30.00 +0100`, the format iOS writes into both header and body.
    static func date(from string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss.SS Z", "yyyy-MM-dd HH:mm:ss Z"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }
}
