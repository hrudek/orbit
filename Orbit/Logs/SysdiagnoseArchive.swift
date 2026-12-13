import Foundation
#if canImport(Compression)
import Compression
#endif

/// Reads a tar stream fed in chunks: lists every member and keeps the start of text files, within
/// fixed limits, so a sysdiagnose of several hundred megabytes never sits in memory.
struct TarScanner {
    struct Limits {
        var maxListed = 5000
        var maxTextFiles = 60
        var maxTextBytesPerFile = 256 * 1024
        var maxTextBytes = 4 * 1024 * 1024
    }

    static let textExtensions: Set<String> = ["log", "txt", "ips", "crash", "json", "csv", "out", "err"]

    let limits: Limits
    private(set) var members: [SysdiagnoseArchive.Member] = []
    private(set) var memberCount = 0
    private(set) var texts: [SysdiagnoseArchive.TextFile] = []
    private(set) var finished = false
    private var textBytes = 0

    private enum State {
        case header
        case content(remaining: Int, padding: Int, kind: ContentKind)
    }

    private enum ContentKind {
        case skip
        case text(index: Int, room: Int)
        case longName(Data)
        case pax(Data)
    }

    private var state = State.header
    private var pending = Data()
    private var nextName: String?

    init(limits: Limits = Limits()) {
        self.limits = limits
    }

    mutating func feed(_ chunk: Data) {
        var data = pending + chunk
        pending = Data()
        while !finished, !data.isEmpty {
            switch state {
            case .header:
                guard data.count >= 512 else {
                    pending = data
                    return
                }
                let block = Data(data.prefix(512))
                data = Data(data.dropFirst(512))
                readHeader(block)
            case .content(var remaining, let padding, var kind):
                let take = min(remaining, data.count)
                let piece = data.prefix(take)
                switch kind {
                case .skip: break
                case .text(let index, let room):
                    let kept = piece.prefix(room)
                    texts[index].data.append(kept)
                    textBytes += kept.count
                    kind = .text(index: index, room: room - kept.count)
                    if kept.count < piece.count { texts[index].truncated = true }
                case .longName(let name): kind = .longName(name + piece.prefix(Self.maxMetadataBytes - name.count))
                case .pax(let records): kind = .pax(records + piece.prefix(Self.maxMetadataBytes - records.count))
                }
                data = Data(data.dropFirst(take))
                remaining -= take
                if remaining > 0 {
                    state = .content(remaining: remaining, padding: padding, kind: kind)
                } else {
                    finishContent(kind)
                    state = padding > 0 ? .content(remaining: padding, padding: 0, kind: .skip) : .header
                }
            }
        }
    }

    private mutating func readHeader(_ block: Data) {
        let bytes = [UInt8](block)
        if bytes.allSatisfy({ $0 == 0 }) {
            finished = true
            return
        }
        // A size that is negative or does not fit means the archive is damaged: stop reading it.
        guard let size = Self.size(bytes[124..<136]), size >= 0 else {
            finished = true
            return
        }
        let type = bytes[156]
        var name = Self.string(bytes[0..<100])
        if bytes[257..<262].elementsEqual("ustar".utf8) {
            let prefix = Self.string(bytes[345..<500])
            if !prefix.isEmpty { name = prefix + "/" + name }
        }
        let padding = (512 - size % 512) % 512
        let kind: ContentKind
        switch type {
        case UInt8(ascii: "L"): kind = .longName(Data())
        case UInt8(ascii: "x"): kind = .pax(Data())
        default:
            let path = nextName ?? name
            nextName = nil
            kind = memberKind(path: path, size: size, isFile: type == UInt8(ascii: "0") || type == 0)
        }
        if size == 0 {
            finishContent(kind)
            state = .header
        } else {
            state = .content(remaining: size, padding: padding, kind: kind)
        }
    }

    private mutating func memberKind(path: String, size: Int, isFile: Bool) -> ContentKind {
        guard isFile else { return .skip }
        memberCount += 1
        if members.count < limits.maxListed {
            members.append(SysdiagnoseArchive.Member(path: path, size: size))
        }
        let ext = (path as NSString).pathExtension.lowercased()
        guard Self.textExtensions.contains(ext), texts.count < limits.maxTextFiles else { return .skip }
        let room = min(limits.maxTextBytesPerFile, limits.maxTextBytes - textBytes)
        guard room > 0 else { return .skip }
        texts.append(SysdiagnoseArchive.TextFile(path: path, size: size, data: Data(), truncated: false))
        return .text(index: texts.count - 1, room: room)
    }

    private mutating func finishContent(_ kind: ContentKind) {
        switch kind {
        case .longName(let data): nextName = Self.string(data)
        case .pax(let data): nextName = Self.paxPath(data) ?? nextName
        case .skip, .text: break
        }
    }

    /// The most of a long name or PAX header kept; the rest is skipped.
    static let maxMetadataBytes = 64 * 1024

    /// Octal, NUL- or space-terminated; GNU base-256 when the high bit of the first byte is set.
    /// Nil for a negative base-256 value (sign bit 0x40), one that does not fit in an `Int`, or a field
    /// with anything but octal digits.
    static func size(_ field: ArraySlice<UInt8>) -> Int? {
        if let first = field.first, first & 0x80 != 0 {
            guard first & 0x40 == 0 else { return nil }
            var value = Int(first & 0x3F)
            for byte in field.dropFirst() {
                guard value <= Int.max >> 8 else { return nil }
                value = value << 8 | Int(byte)
            }
            return value
        }
        let digits = field.prefix { $0 != 0 && $0 != 0x20 }.drop { $0 == 0x20 }
        // Octal digits only: `Int(_:radix:)` would also take a sign, and "-1" is no size.
        guard digits.allSatisfy({ (0x30...0x37).contains($0) }) else { return nil }
        return digits.isEmpty ? 0 : Int(String(decoding: digits, as: UTF8.self), radix: 8)
    }

    private static func string<C: Collection<UInt8>>(_ bytes: C) -> String {
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// PAX records are `<length> <key>=<value>\n`.
    private static func paxPath(_ data: Data) -> String? {
        String(decoding: data, as: UTF8.self).split(separator: "\n").lazy.compactMap { record -> String? in
            guard let space = record.firstIndex(of: " ") else { return nil }
            let pair = record[record.index(after: space)...]
            return pair.hasPrefix("path=") ? String(pair.dropFirst(5)) : nil
        }.first
    }
}

/// What Orbit shows of a sysdiagnose: the file list and the beginning of its text logs. The binary
/// unified log (`system_logs.logarchive`) needs `log show` on a Mac and is only listed.
struct SysdiagnoseArchive: Sendable {
    struct Member: Hashable, Sendable {
        var path: String
        var size: Int
    }

    struct TextFile: Hashable, Sendable, Identifiable {
        var path: String
        var size: Int
        var data: Data
        var truncated: Bool

        var id: String { path }
        var text: String { String(decoding: data, as: UTF8.self) }
    }

    var members: [Member]
    var memberCount: Int
    var texts: [TextFile]

    enum ReadError: Error, LocalizedError {
        case unsupported
        case corrupt

        var errorDescription: String? {
            switch self {
            case .unsupported: "This archive format is not supported. Import a .tar.gz sysdiagnose or an unpacked folder."
            case .corrupt: "The archive is damaged or incomplete."
            }
        }
    }

    init(members: [Member], memberCount: Int, texts: [TextFile]) {
        self.members = members
        self.memberCount = memberCount
        self.texts = texts
    }

    init(scanner: TarScanner) {
        self.init(members: scanner.members, memberCount: scanner.memberCount, texts: scanner.texts)
    }

    /// A `.tar.gz`/`.tgz`, a `.tar`, or an unpacked folder.
    static func read(url: URL, limits: TarScanner.Limits = .init()) throws -> SysdiagnoseArchive {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return try read(folder: url, limits: limits)
        }
        var scanner = TarScanner(limits: limits)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".tar") {
            while !scanner.finished, let chunk = try handle.read(upToCount: 1 << 16), !chunk.isEmpty {
                scanner.feed(chunk)
            }
        } else if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") {
            try gunzip(handle) { scanner.feed($0); return !scanner.finished }
        } else {
            throw ReadError.unsupported
        }
        return SysdiagnoseArchive(scanner: scanner)
    }

    private static func read(folder: URL, limits: TarScanner.Limits) throws -> SysdiagnoseArchive {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)
        let base = folder.standardizedFileURL.path
        var members: [Member] = []
        var texts: [TextFile] = []
        var count = 0
        var textBytes = 0
        while let file = enumerator?.nextObject() as? URL {
            let values = try file.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true else { continue }
            let path = String(file.standardizedFileURL.path.dropFirst(base.count + 1))
            let size = values.fileSize ?? 0
            count += 1
            if members.count < limits.maxListed { members.append(Member(path: path, size: size)) }
            let room = min(limits.maxTextBytesPerFile, limits.maxTextBytes - textBytes)
            guard TarScanner.textExtensions.contains(file.pathExtension.lowercased()), texts.count < limits.maxTextFiles, room > 0,
                  let handle = try? FileHandle(forReadingFrom: file) else { continue }
            let data = (try? handle.read(upToCount: room)) ?? Data()
            try? handle.close()
            textBytes += data.count
            texts.append(TextFile(path: path, size: size, data: data, truncated: size > data.count))
        }
        return SysdiagnoseArchive(members: members.sorted { $0.path < $1.path }, memberCount: count,
                                  texts: texts.sorted { $0.path < $1.path })
    }

    /// The length of a gzip member header (RFC 1952), or nil if `data` does not start with one.
    static func gzipHeaderLength(_ data: Data) -> Int? {
        let bytes = [UInt8](data.prefix(4096))
        guard bytes.count >= 10, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 8 else { return nil }
        let flags = bytes[3]
        var offset = 10
        if flags & 0x04 != 0 {
            guard bytes.count >= offset + 2 else { return nil }
            offset += 2 + Int(bytes[offset]) + Int(bytes[offset + 1]) << 8
        }
        for flag in [UInt8(0x08), 0x10] where flags & flag != 0 {
            guard let end = bytes[min(offset, bytes.count)...].firstIndex(of: 0) else { return nil }
            offset = end + 1
        }
        if flags & 0x02 != 0 { offset += 2 }
        return offset <= bytes.count ? offset : nil
    }

    /// Inflates a gzip file in chunks; `consume` returns false to stop early.
    private static func gunzip(_ handle: FileHandle, consume: (Data) -> Bool) throws {
        #if canImport(Compression)
        guard let head = try handle.read(upToCount: 4096), let headerLength = gzipHeaderLength(head) else { throw ReadError.corrupt }
        var input = Data(head.dropFirst(headerLength))
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ReadError.corrupt
        }
        defer { compression_stream_destroy(stream) }
        let outputSize = 1 << 16
        let output = UnsafeMutablePointer<UInt8>.allocate(capacity: outputSize)
        defer { output.deallocate() }
        var atEnd = false
        while true {
            if input.isEmpty, !atEnd {
                let chunk = try handle.read(upToCount: 1 << 16) ?? Data()
                atEnd = chunk.isEmpty
                input = chunk
            }
            let status: compression_status = input.withUnsafeBytes { raw in
                stream.pointee.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(output)
                stream.pointee.src_size = raw.count
                stream.pointee.dst_ptr = output
                stream.pointee.dst_size = outputSize
                return compression_stream_process(stream, atEnd ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
            }
            input = Data(input.suffix(stream.pointee.src_size))
            let produced = outputSize - stream.pointee.dst_size
            if produced > 0, !consume(Data(bytes: output, count: produced)) { return }
            switch status {
            case COMPRESSION_STATUS_END: return
            case COMPRESSION_STATUS_OK:
                if atEnd, produced == 0 { throw ReadError.corrupt }
            default: throw ReadError.corrupt
            }
        }
        #else
        throw ReadError.unsupported
        #endif
    }
}
