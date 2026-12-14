import Foundation
import Testing

private func temporaryURL(_ name: String) -> URL {
    FileManager.default.temporaryDirectory.appending(path: "orbit-logs-\(UUID().uuidString)/\(name)")
}

private func entry(_ message: String, level: OrbitLogLevel = .info, source: OrbitLogSource = .app,
                   date: Date = Date(timeIntervalSince1970: 1_800_000_000), detail: String? = nil) -> OrbitLogEntry {
    OrbitLogEntry(date: date, level: level, source: source, category: "test", message: message, detail: detail)
}

@Suite struct LogBufferTests {
    @Test func staysUnderItsSizeAndKeepsTheNewestEntries() throws {
        let buffer = OrbitLogBuffer(url: temporaryURL("log.jsonl"), maxBytes: 4096)
        for index in 0..<500 {
            buffer.append(entry("message \(index)"))
        }
        let size = try #require(try FileManager.default.attributesOfItem(atPath: buffer.url.path)[.size] as? Int)
        #expect(size <= 4096)
        let messages = buffer.entries().map(\.message)
        #expect(messages.last == "message 499")
        #expect(messages.count > 5)
        #expect(messages == messages.sorted { Int($0.dropFirst(8))! < Int($1.dropFirst(8))! })
    }

    @Test func writersWithSeparateLocksDoNotCorruptTheFile() throws {
        let url = temporaryURL("log.jsonl")
        // Two instances stand in for the app and an extension: they share only the file lock.
        let writers = [OrbitLogBuffer(url: url, maxBytes: 64 * 1024), OrbitLogBuffer(url: url, maxBytes: 64 * 1024)]
        DispatchQueue.concurrentPerform(iterations: 8) { worker in
            for index in 0..<150 {
                writers[worker % 2].append(entry("worker \(worker) entry \(index)", detail: String(repeating: "x", count: 40)))
            }
        }
        let data = try Data(contentsOf: url)
        let lines = data.split(separator: 0x0A)
        #expect(data.count <= 64 * 1024)
        #expect(!lines.isEmpty)
        #expect(writers[0].entries().count == lines.count)
        for worker in 0..<8 {
            let indices = writers[1].entries().filter { $0.message.hasPrefix("worker \(worker) ") }.map { Int($0.message.split(separator: " ").last!)! }
            #expect(indices == indices.sorted())
        }
    }

    @Test func removeAllEmptiesTheBuffer() {
        let buffer = OrbitLogBuffer(url: temporaryURL("log.jsonl"))
        buffer.append(entry("one"))
        buffer.removeAll()
        #expect(buffer.entries().isEmpty)
    }
}

@Suite struct LogFilterTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    var entries: [OrbitLogEntry] {
        [
            entry("sync done", level: .info, source: .app, date: now.addingTimeInterval(-60)),
            entry("Timeline failed", level: .error, source: .widgets, date: now.addingTimeInterval(-7200)),
            entry("old crash", level: .fault, source: .imported, date: now.addingTimeInterval(-10 * 86_400)),
            entry("noise", level: .debug, source: .osLog, date: now.addingTimeInterval(-30)),
        ]
    }

    @Test func defaultShowsEverythingNewestFirst() {
        #expect(LogFilter().apply(to: entries, now: now).map(\.message) == ["noise", "sync done", "Timeline failed", "old crash"])
    }

    @Test func levelIsAMinimum() {
        let filter = LogFilter(minimumLevel: .error)
        #expect(filter.apply(to: entries, now: now).map(\.message) == ["Timeline failed", "old crash"])
    }

    @Test func sourcesTimeRangeAndText() {
        #expect(LogFilter(sources: [.widgets, .imported]).apply(to: entries, now: now).map(\.message) == ["Timeline failed", "old crash"])
        #expect(LogFilter(timeRange: .lastHour).apply(to: entries, now: now).map(\.message) == ["noise", "sync done"])
        #expect(LogFilter(timeRange: .last7Days).apply(to: entries, now: now).count == 3)
        #expect(LogFilter(text: "TIMELINE").apply(to: entries, now: now).map(\.message) == ["Timeline failed"])
        #expect(LogFilter(text: "  ").apply(to: entries, now: now).count == 4)
    }

    @Test func summaryNamesOnlyActiveFilters() {
        #expect(LogFilter().summary == "none")
        let filter = LogFilter(minimumLevel: .error, sources: [.app, .widgets], timeRange: .last24Hours, text: "sync")
        #expect(filter.summary == "level ≥ Error; sources: Orbit app, Widgets; last 24 hours; text \"sync\"")
    }
}

@Suite struct IPSReportTests {
    static let crash = """
    {"app_name":"Orbit","timestamp":"2026-12-12 10:15:30.00 +0100","app_version":"0.1.0","build_version":"7","bundleID":"dev.rudek.orbit","bug_type":"309","os_version":"iPhone OS 27.1 (24B5)","incident_id":"11111111-2222-3333-4444-555555555555","name":"Orbit"}
    {"modelCode":"iPhone99,1","procName":"Orbit","bug_type":"309","osVersion":{"train":"iPhone OS 27.1","build":"24B5"},
     "exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP","codes":"0x0000000000000001, 0x0000000100abc123"},
     "termination":{"namespace":"SIGNAL","indicator":"Trace/BPT trap: 5"},
     "faultingThread":1,
     "threads":[{"id":1,"queue":"com.apple.main-thread","frames":[]},
                {"id":2,"triggered":true,"name":"worker","frames":[
                  {"imageOffset":1000,"symbol":"MiniAppStore.load()","symbolLocation":120,"imageIndex":0},
                  {"imageOffset":2048,"imageIndex":1},
                  {"imageOffset":4096,"imageIndex":9}]}],
     "usedImages":[{"name":"Orbit"},{"name":"libswiftCore.dylib"}]}
    """

    @Test func readsACrashReport() throws {
        let report = try IPSReport(data: Data(Self.crash.utf8))
        #expect(report.kind == "Crash")
        #expect(report.appName == "Orbit")
        #expect(report.appVersion == "0.1.0 (7)")
        #expect(report.osVersion == "iPhone OS 27.1 (24B5)")
        #expect(report.deviceModel == "iPhone99,1")
        #expect(report.timestamp == Date(timeIntervalSince1970: 1_797_066_930))
        #expect(report.exception == "EXC_BREAKPOINT (SIGTRAP), codes 0x0000000000000001, 0x0000000100abc123")
        #expect(report.termination == "SIGNAL, Trace/BPT trap: 5")
        #expect(report.crashedThread == .init(index: 1, name: "worker",
                                              frames: ["Orbit  MiniAppStore.load() + 120", "libswiftCore.dylib  + 2048", "???  + 4096"]))
        #expect(report.summary.contains("Crashed thread 1 (worker):\n0  Orbit  MiniAppStore.load() + 120"))

        let entry = report.entry(fileName: "Orbit.ips", importedAt: .now)
        #expect(entry.level == .fault)
        #expect(entry.source == .imported)
        #expect(entry.message == "Orbit – Crash: EXC_BREAKPOINT (SIGTRAP), codes 0x0000000000000001, 0x0000000100abc123")
        #expect(entry.origin == "Orbit.ips")
    }

    @Test func findsTheTriggeredThreadWithoutFaultingThread() throws {
        let text = Self.crash.replacingOccurrences(of: "\"faultingThread\":1,", with: "")
        #expect(try IPSReport(data: Data(text.utf8)).crashedThread?.index == 1)
    }

    @Test func keepsATextBodyAsPreview() throws {
        let text = """
        {"bug_type":"211","timestamp":"2026-12-12 10:15:30.00 +0100","os_version":"iPhone OS 27.1 (24B5)"}
        {"name":"one"}
        {"name":"two"}
        """
        let report = try IPSReport(data: Data(text.utf8))
        #expect(report.kind == "Analytics")
        #expect(!report.isCrash)
        #expect(report.bodyPreview == "{\"name\":\"one\"}\n{\"name\":\"two\"}")
        #expect(report.entry(fileName: "a.ips", importedAt: .now).level == .notice)
    }

    @Test func shortensLongBodies() throws {
        let text = "{\"bug_type\":\"288\"}\n" + String(repeating: "a", count: IPSReport.maxBodyPreview + 10)
        let preview = try #require(try IPSReport(data: Data(text.utf8)).bodyPreview)
        #expect(preview.count == IPSReport.maxBodyPreview + 2)
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: IPSReport.ParseError.self) { try IPSReport(data: Data("hello\nworld".utf8)) }
    }
}

@Suite struct MetricKitDiagnosticsTests {
    @Test func turnsEachDiagnosticIntoAnEntry() throws {
        let json = """
        {"crashDiagnostics":[{"diagnosticMetaData":{"exceptionType":1,"signal":11,"terminationReason":"Namespace SIGNAL, Code 11","appVersion":"0.1.0"},
          "callStackTree":{"callStacks":[{"threadAttributed":false,"callStackRootFrames":[{"binaryName":"Other","offsetIntoBinaryTextSegment":1}]},
                                         {"threadAttributed":true,"callStackRootFrames":[{"binaryName":"Orbit","offsetIntoBinaryTextSegment":10,
                                           "subFrames":[{"binaryName":"UIKitCore","offsetIntoBinaryTextSegment":20}]}]}]}}],
         "hangDiagnostics":[{"diagnosticMetaData":{"hangDuration":"3.1 sec"}}],
         "cpuExceptionDiagnostics":[{"diagnosticMetaData":{"totalCPUTime":"90 sec"}}]}
        """
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = MetricKitDiagnostics.entries(payload: try JSONValue.decode(Data(json.utf8)), date: date)
        #expect(entries.map(\.message) == ["Crash: Namespace SIGNAL, Code 11, exception type 1, signal 11", "Hang: 3.1 sec", "CPU exception: 90 sec CPU time"])
        #expect(entries.map(\.level) == [.fault, .error, .error])
        #expect(entries.allSatisfy { $0.source == .metricKit && $0.date == date })
        #expect(entries[0].detail?.contains("0  Orbit  + 10\n1  UIKitCore  + 20") == true)
    }
}

@Suite struct SysdiagnoseTests {
    private static func header(name: String, size: Int, type: Character = "0") -> Data {
        var block = [UInt8](repeating: 0, count: 512)
        let nameBytes = Array(name.utf8.prefix(100))
        block.replaceSubrange(0..<nameBytes.count, with: nameBytes)
        let sizeField = Array(String(format: "%011o", size).utf8) + [0]
        block.replaceSubrange(124..<136, with: sizeField)
        block[156] = UInt8(ascii: type.unicodeScalars.first!)
        block.replaceSubrange(257..<263, with: Array("ustar\0".utf8))
        return Data(block)
    }

    private static func member(_ name: String, _ content: Data, type: Character = "0") -> Data {
        header(name: name, size: content.count, type: type) + content + Data(count: (512 - content.count % 512) % 512)
    }

    static var archive: Data {
        let longName = "sysdiagnose/" + String(repeating: "d", count: 120) + "/long.log"
        return member("sysdiagnose/", Data(), type: "5")
            + member("sysdiagnose/logs/a.log", Data("first log\n".utf8))
            + member("sysdiagnose/system_logs.logarchive/0000.tracev3", Data(repeating: 7, count: 1500))
            + member("././@LongLink", Data((longName + "\0").utf8), type: "L")
            + member(longName, Data(String(repeating: "z", count: 900).utf8))
            + member("sysdiagnose/big.txt", Data(String(repeating: "b", count: 3000).utf8))
            + Data(count: 1024)
    }

    @Test(arguments: [1, 100, 512, 4096])
    func listsMembersAndKeepsBoundedText(chunkSize: Int) {
        var scanner = TarScanner(limits: .init(maxListed: 10, maxTextFiles: 10, maxTextBytesPerFile: 1000, maxTextBytes: 1500))
        var offset = 0
        let data = Self.archive
        while offset < data.count {
            scanner.feed(data[offset..<min(offset + chunkSize, data.count)])
            offset += chunkSize
        }
        #expect(scanner.finished)
        #expect(scanner.memberCount == 4)
        let longName = "sysdiagnose/" + String(repeating: "d", count: 120) + "/long.log"
        #expect(scanner.members.map(\.path) == ["sysdiagnose/logs/a.log", "sysdiagnose/system_logs.logarchive/0000.tracev3",
                                                longName, "sysdiagnose/big.txt"])
        #expect(scanner.members[1].size == 1500)
        #expect(scanner.texts.map(\.path) == ["sysdiagnose/logs/a.log", longName, "sysdiagnose/big.txt"])
        #expect(scanner.texts[0].text == "first log\n")
        #expect(scanner.texts[1].data.count == 900 && !scanner.texts[1].truncated)
        // 1500 total: 10 + 900 leave 590 for the last file.
        #expect(scanner.texts[2].data.count == 590 && scanner.texts[2].truncated)
    }

    @Test func limitsTheListing() {
        var scanner = TarScanner(limits: .init(maxListed: 2, maxTextFiles: 1))
        scanner.feed(Self.archive)
        #expect(scanner.members.count == 2)
        #expect(scanner.memberCount == 4)
        #expect(scanner.texts.count == 1)
    }

    @Test func readsBase256Sizes() {
        #expect(TarScanner.size([0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01, 0x00]) == 256)
        #expect(TarScanner.size(Array("00000001750\0".utf8)[...]) == 1000)
        #expect(TarScanner.size(([0x80] + [UInt8](repeating: 0xFF, count: 11))[...]) == nil)
        #expect(TarScanner.size([UInt8](repeating: 0xFF, count: 12)[...]) == nil)
        #expect(TarScanner.size(Array("-1\0\0\0\0\0\0\0\0\0\0".utf8)[...]) == nil)
        #expect(TarScanner.size(Array("+7\0\0\0\0\0\0\0\0\0\0".utf8)[...]) == nil)
        #expect(TarScanner.size(Array("00000000009\0".utf8)[...]) == nil)
        #expect(TarScanner.size([UInt8](repeating: 0, count: 12)[...]) == 0)
    }

    @Test func readsSpacePaddedOctalSizes() {
        #expect(TarScanner.size(Array("   1234 \0\0\0\0".utf8)[...]) == 668)
        #expect(TarScanner.size(Array("        1750".utf8)[...]) == 1000)
    }

    @Test(arguments: [[0x80] + [UInt8](repeating: 0xFF, count: 11), Array("-1\0\0\0\0\0\0\0\0\0\0".utf8)])
    func stopsAtADamagedSize(field: [UInt8]) {
        var header = [UInt8](repeating: 0, count: 512)
        header.replaceSubrange(0..<5, with: Array("a.log".utf8))
        header.replaceSubrange(124..<136, with: field)
        header[156] = UInt8(ascii: "0")
        for chunk in [1, 4096] {
            var scanner = TarScanner()
            let archive = Data(header) + Data(repeating: 0x41, count: 1024)
            for start in stride(from: 0, to: archive.count, by: chunk) {
                scanner.feed(archive.subdata(in: start..<min(start + chunk, archive.count)))
            }
            #expect(scanner.finished)
            #expect(scanner.texts.isEmpty)
        }
    }

    @Test func gzipHeaders() {
        #expect(SysdiagnoseArchive.gzipHeaderLength(Data([0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 3, 0xAA])) == 10)
        let named = Data([0x1F, 0x8B, 8, 0x08, 0, 0, 0, 0, 0, 3]) + Data("a.tar\0".utf8) + Data([0xAA])
        #expect(SysdiagnoseArchive.gzipHeaderLength(named) == 16)
        #expect(SysdiagnoseArchive.gzipHeaderLength(Data("plain".utf8)) == nil)
    }

    @Test func readsAnUnpackedFolder() throws {
        let folder = temporaryURL("sysdiagnose")
        try FileManager.default.createDirectory(at: folder.appending(path: "logs"), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: folder.appending(path: "logs/a.log"))
        try Data([1, 2, 3]).write(to: folder.appending(path: "blob.bin"))
        let archive = try SysdiagnoseArchive.read(url: folder)
        #expect(archive.members.map(\.path) == ["blob.bin", "logs/a.log"])
        #expect(archive.texts.map(\.text) == ["hello"])
    }

    @Test func readsAPlainTar() throws {
        let url = temporaryURL("sysdiagnose.tar")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.archive.write(to: url)
        #expect(try SysdiagnoseArchive.read(url: url).memberCount == 4)
    }
}

@Suite struct LogExportTests {
    let device = LogDeviceInfo(model: "iPhone99,1", system: "iOS 27.1", appVersion: "0.1.0 (7)")

    func export(_ count: Int) -> LogExport {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return LogExport(entries: (0..<count).map { entry("entry \($0)", date: start.addingTimeInterval(Double($0))) }.shuffled(),
                         device: device, filterSummary: "none", exportedAt: start)
    }

    @Test func textHasHeaderAndEntriesInOrder() {
        let rendered = export(3).render(.text)
        #expect(rendered.omitted == 0)
        #expect(rendered.text.hasPrefix("Orbit logs\nDevice: iPhone99,1, iOS 27.1\nApp: Orbit 0.1.0 (7)\nExported: 2027-01-15T08:00:00.000Z\nFilter: none\nEntries: 3\n\n"))
        #expect(!rendered.text.contains("Truncated"))
        let lines = rendered.text.split(separator: "\n").filter { $0.contains("entry ") }
        #expect(lines.map { String($0.suffix(7)) } == ["entry 0", "entry 1", "entry 2"])
        #expect(lines[0] == "2027-01-15T08:00:00.000Z  INFO  [Orbit app] dev.rudek.orbit/test  entry 0")
    }

    @Test(arguments: LogExportFormat.allCases)
    func truncationKeepsTheNewestAndSaysSo(format: LogExportFormat) throws {
        let rendered = export(400).render(format, maxBytes: 8000)
        #expect(rendered.data.count <= 8000)
        #expect(rendered.omitted > 0)
        #expect(rendered.included + rendered.omitted == 400)
        #expect(rendered.text.contains("\(rendered.omitted) older entries omitted"))
        #expect(rendered.text.contains("entry 399"))
        #expect(!rendered.text.contains("\"entry \(rendered.omitted - 1)\"") && !rendered.text.contains("  entry \(rendered.omitted - 1)\n"))
        if format == .json {
            let value = try JSONValue.decode(rendered.data)
            #expect(value["entries"]?.array?.count == rendered.included)
            #expect(value["export"]?["truncated"]?.bool == true)
        }
    }

    @Test func jsonIsValidUntruncated() throws {
        let value = try JSONValue.decode(export(2).render(.json).data)
        #expect(value["export"]?["device"]?.string == "iPhone99,1")
        #expect(value["entries"]?.array?.map { $0["message"]?.string } == ["entry 0", "entry 1"])
    }

    @Test func cutsHugeDetails() {
        let big = OrbitLogEntry(date: .now, level: .fault, source: .imported, category: "Crash", message: "crash",
                                detail: String(repeating: "x", count: LogExport.maxDetailCharacters + 100))
        #expect(LogExport.line(for: big).hasSuffix("[detail cut]"))
    }

    @Test func fileNameHasTheDateAndExtension() {
        #expect(export(0).fileName(.json).hasPrefix("orbit-logs-2027011"))
        #expect(export(0).fileName(.json).hasSuffix(".json"))
    }
}

@Suite struct LogHandoffTests {
    @Test func shortLogsOpenAPrefilledChat() throws {
        guard case .open(let url) = LogHandoff.action(for: .claude, logs: "ERROR a+b=c & d") else {
            Issue.record("expected a prefilled link")
            return
        }
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.host == "claude.ai")
        #expect(components.path == "/new")
        #expect(components.queryItems?.first?.value == LogHandoff.prompt(logs: "ERROR a+b=c & d"))
        #expect(url.absoluteString.contains("a%2Bb%3Dc%20%26%20d"))
    }

    @Test func longLogsGoThroughTheClipboard() {
        let logs = String(repeating: "x", count: LogHandoff.maxURLLength)
        #expect(LogHandoff.action(for: .chatGPT, logs: logs) == .copyAndOpen(LogHandoff.prompt(logs: logs), URL(string: "https://chatgpt.com/#native")!))
    }

    @Test(arguments: LogHandoff.ChatApp.allCases)
    func decisionFollowsTheEncodedLength(app: LogHandoff.ChatApp) throws {
        // Spaces triple when encoded, so the decision must use the encoded URL, not the text length.
        let overhead = try #require(app.prefilledURL(prompt: LogHandoff.prompt(logs: ""))).absoluteString.count
        let fits = String(repeating: "a", count: LogHandoff.maxURLLength - overhead)
        let tooLong = String(repeating: " ", count: (LogHandoff.maxURLLength - overhead) / 3 + 1)
        guard case .open = LogHandoff.action(for: app, logs: fits) else {
            Issue.record("expected a prefilled link at exactly the limit")
            return
        }
        guard case .copyAndOpen = LogHandoff.action(for: app, logs: tooLong) else {
            Issue.record("expected the clipboard past the limit")
            return
        }
    }

    @Test func analysisReadsTheSummary() {
        #expect(LogAnalysis.summary(from: AIReply(text: "{\"summary\": \"• Timeout in sync\"}")) == "• Timeout in sync")
        #expect(LogAnalysis.summary(from: AIReply(text: "```json\n{\"summary\": \"• A\"}\n```")) == "• A")
        #expect(LogAnalysis.summary(from: AIReply(text: "No errors.")) == "No errors.")
        #expect(LogAnalysis.conversation(logs: "L").turns == [.user(LogHandoff.prompt(logs: "L"))])
    }
}

@Suite struct LogMergeTests {
    @Test func dropsUnifiedLogCopiesOfBufferEntries() {
        let date = Date(timeIntervalSince1970: 1_800_000_000.9)
        let written = entry("sync failed", level: .error, date: date)
        let mirror = OrbitLogEntry(date: date.addingTimeInterval(0.2), level: .error, source: .osLog, category: "executor", message: "sync failed")
        let foreign = OrbitLogEntry(date: date, level: .info, source: .osLog, subsystem: "com.apple.network", category: "c", message: "sync failed")
        let unrelated = OrbitLogEntry(date: date.addingTimeInterval(5), level: .error, source: .osLog, category: "executor", message: "sync failed")
        let merged = LogMerge.merge(buffer: [written], osLog: [mirror, foreign, unrelated])
        #expect(merged.map(\.id) == [written.id, foreign.id, unrelated.id])
    }
}

@Suite struct TextPrefixTests {
    @Test func tellsWhetherTheFileGoesOnPastTheLimit() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "prefix-\(UUID()).log")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("abcdef".utf8).write(to: url)
        #expect(try TextPrefix.read(url, limit: 6) == TextPrefix(text: "abcdef", truncated: false))
        #expect(try TextPrefix.read(url, limit: 10) == TextPrefix(text: "abcdef", truncated: false))
        #expect(try TextPrefix.read(url, limit: 4) == TextPrefix(text: "abcd", truncated: true))
    }
}
