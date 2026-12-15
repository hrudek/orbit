import Foundation

struct TextPrefix: Equatable, Sendable {
    var text: String
    var truncated: Bool

    static func read(_ url: URL, limit: Int) throws -> TextPrefix {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        return TextPrefix(text: String(decoding: data.prefix(limit), as: UTF8.self), truncated: data.count > limit)
    }
}
