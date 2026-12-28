import Foundation

struct RexTheme: Equatable, Sendable {
    /// Hex colors as the server sends them; nil is the built-in color.
    var foreground: String?
    var background: String?
    var cursor: String?
    /// `index=RRGGBB`, only the changed ones.
    var palette: [String]
    /// `light` or `dark`; nil when the terminal decides from the background.
    var scheme: String?
}

/// Splits a terminal's data stream into the bytes for the emulator and Rex's own messages
/// (`ESC _ rex1;<nonce>;<json> ESC \`). A look-alike with another nonce was printed by a program and stays in the bytes.
struct RexStreamParser {
    enum Item: Equatable {
        case bytes(Data)
        case message(JSONValue)
    }

    static let maxMessageBytes = 256 * 1024

    private let start: Data
    private static let end = Data([0x1b, 0x5c])
    private var held = Data()

    init(nonce: UInt64) {
        start = Data("\u{1b}_rex1;\(nonce);".utf8)
    }

    mutating func feed(_ data: Data) -> [Item] {
        held.append(data)
        var items: [Item] = []
        func emit(_ bytes: Data) {
            if !bytes.isEmpty { items.append(.bytes(Data(bytes))) }
        }
        while !held.isEmpty {
            guard let opening = held.range(of: start) else {
                let keep = partialStart()
                emit(held.dropLast(keep))
                held = Data(held.suffix(keep))
                break
            }
            emit(held[..<opening.lowerBound])
            guard let closing = held.range(of: Self.end, in: opening.upperBound..<held.endIndex) else {
                held = Data(held[opening.lowerBound...])
                if held.count > Self.maxMessageBytes {
                    emit(held)
                    held = Data()
                }
                break
            }
            if let message = try? JSONValue.decode(Data(held[opening.upperBound..<closing.lowerBound])) {
                items.append(.message(message))
            }
            held = Data(held[closing.upperBound...])
        }
        return items
    }

    /// How many bytes at the end could be the beginning of a message.
    private func partialStart() -> Int {
        let longest = min(held.count, start.count - 1)
        return stride(from: longest, to: 0, by: -1).first { held.suffix($0).elementsEqual(start.prefix($0)) } ?? 0
    }
}

/// The binary messages that open or resume a data connection.
enum RexHandshake {
    struct Welcome: Equatable {
        var token: Data
        var nonce: UInt64
    }

    enum Answer: Equatable {
        case welcome(Welcome)
        case reject(reason: UInt8)
    }

    /// Nil for a ticket that is not 16 bytes of base64url.
    static func hello(ticket: String) -> Data? {
        let base64 = ticket.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let bytes = Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4)),
              bytes.count == 16 else { return nil }
        return [0x01] + bytes
    }

    static func resume(token: Data, received: UInt64) -> Data {
        [0x02] + token + withUnsafeBytes(of: received.littleEndian) { Data($0) }
    }

    static func answer(_ data: Data) -> Answer? {
        let bytes = Data(data)
        if bytes.count >= 2, bytes[0] == 0x82 { return .reject(reason: bytes[1]) }
        guard bytes.count == 32, bytes[0] == 0x81 else { return nil }
        let nonce = bytes[24..<32].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return .welcome(Welcome(token: Data(bytes[1..<17]), nonce: nonce))
    }
}
