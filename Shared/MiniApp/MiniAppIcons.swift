import Foundation

public enum MiniAppIconWeight: String, Codable, Sendable {
    case thin, light, regular, bold, fill, duotone

    /// Weights icons.json no longer has: accepted for older manifests and drawn as the icon's default weight.
    public var isLegacy: Bool { MiniAppIcons.legacyWeights.contains(rawValue) }
}

/// The icons of docs/icons/icons.json: Phosphor icons in regular, fill and bold, and Orbit's weather glyphs (only
/// `fill`).
public enum MiniAppIcons {
    public static let grid = 256.0

    public static func exists(_ name: String) -> Bool {
        phosphorNames.contains(name) || glyphNames.contains(name)
    }

    public static func weights(of name: String) -> [MiniAppIconWeight] {
        if glyphNames.contains(name) { return [.fill] }
        return phosphorNames.contains(name) ? weights.compactMap(MiniAppIconWeight.init(rawValue:)) : []
    }

    /// The weight drawn: the requested one when the icon has it, else `regular`, else the icon's only weight.
    public static func weight(of name: String, requested: MiniAppIconWeight?) -> MiniAppIconWeight {
        let available = weights(of: name)
        if let requested, available.contains(requested) { return requested }
        return available.contains(.regular) ? .regular : available.first ?? .regular
    }
}

public struct MiniAppIconLayer: Hashable, Sendable {
    public var path: [MiniAppPathElement]
    public var role: String
    public var opacity: Double
}

/// Reads icon layers from icons.json on demand. The file is memory-mapped and only the requested icons are parsed,
/// which keeps widget extensions within their memory limit.
public final class MiniAppIconStore: @unchecked Sendable {
    public static let bundled: MiniAppIconStore? = Bundle.main.url(forResource: "icons", withExtension: "json").map(MiniAppIconStore.init)

    private let url: URL
    private let lock = NSLock()
    private var data: Data?
    private var ranges: [String: Range<Int>] = [:]
    private var parsed: [String: [MiniAppIconLayer]] = [:]

    public init(url: URL) {
        self.url = url
    }

    public var names: [String] {
        lock.withLock {
            load()
            return ranges.keys.sorted()
        }
    }

    public func layers(_ name: String, weight: MiniAppIconWeight) -> [MiniAppIconLayer]? {
        lock.withLock {
            let key = "\(name)/\(weight.rawValue)"
            if let layers = parsed[key] { return layers }
            load()
            guard let data, let range = ranges[name],
                  let icon = try? JSONSerialization.jsonObject(with: data.subdata(in: range)) as? [String: Any],
                  let entries = icon[weight.rawValue] as? [[String: Any]] else { return nil }
            let layers = entries.compactMap { entry -> MiniAppIconLayer? in
                guard let d = entry["d"] as? String, let path = try? MiniAppPathElement.parse(d) else { return nil }
                return MiniAppIconLayer(path: path, role: entry["role"] as? String ?? "main", opacity: entry["opacity"] as? Double ?? 1)
            }
            parsed[key] = layers
            return layers
        }
    }

    /// Indexes the lines `    "<name>": {...},` that scripts/generate-icons.mjs writes, one per icon.
    private func load() {
        guard data == nil, let mapped = try? Data(contentsOf: url, options: .alwaysMapped) else { return }
        data = mapped
        let prefix = Array("\n    \"".utf8)
        mapped.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var index = 0
            while let start = Self.find(prefix, in: bytes, from: index) {
                let nameStart = start + prefix.count
                guard let nameEnd = Self.find(Array("\": ".utf8), in: bytes, from: nameStart) else { return }
                var lineEnd = Self.find([UInt8(ascii: "\n")], in: bytes, from: nameEnd) ?? bytes.count
                index = lineEnd
                if bytes[lineEnd - 1] == UInt8(ascii: ",") { lineEnd -= 1 }
                let name = String(decoding: UnsafeRawBufferPointer(rebasing: bytes[nameStart..<nameEnd]), as: UTF8.self)
                ranges[name] = (nameEnd + 3)..<lineEnd
            }
        }
    }

    private static func find(_ needle: [UInt8], in bytes: UnsafeRawBufferPointer, from start: Int) -> Int? {
        guard let first = needle.first, needle.count <= bytes.count else { return nil }
        var index = start
        while index + needle.count <= bytes.count {
            if bytes[index] == first, needle.indices.allSatisfy({ bytes[index + $0] == needle[$0] }) { return index }
            index += 1
        }
        return nil
    }
}

/// An absolute path element in the 256 grid, parsed from SVG path data; arcs become cubic curves.
public enum MiniAppPathElement: Hashable, Sendable {
    case move(Point)
    case line(Point)
    case quad(Point, control: Point)
    case cubic(Point, control1: Point, control2: Point)
    case close

    public struct Point: Hashable, Sendable {
        public var x: Double
        public var y: Double

        public init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }

        static func + (a: Point, b: Point) -> Point { Point(a.x + b.x, a.y + b.y) }
        static func - (a: Point, b: Point) -> Point { Point(a.x - b.x, a.y - b.y) }
    }

    public struct ParseError: Error, CustomStringConvertible {
        public var description: String
    }

    public static func parse(_ data: String) throws -> [MiniAppPathElement] {
        var scanner = PathScanner(Array(data.utf8))
        var elements: [MiniAppPathElement] = []
        var current = Point(0, 0)
        var start = Point(0, 0)
        var lastControl: Point?
        var command: UInt8?
        while true {
            scanner.skipSeparators()
            guard !scanner.atEnd else { break }
            if let letter = scanner.letter() {
                command = letter
            } else if command == nil || command == UInt8(ascii: "Z") || command == UInt8(ascii: "z") {
                throw ParseError(description: "number without a command at \(scanner.index)")
            }
            guard let letter = command else { break }
            let relative = letter >= UInt8(ascii: "a")
            let origin = relative ? current : Point(0, 0)
            func point() throws -> Point { try Point(scanner.number(), scanner.number()) + origin }
            var control: Point?
            switch letter | 0x20 {
            case UInt8(ascii: "m"):
                current = try point()
                start = current
                elements.append(.move(current))
                command = relative ? UInt8(ascii: "l") : UInt8(ascii: "L")
            case UInt8(ascii: "l"):
                current = try point()
                elements.append(.line(current))
            case UInt8(ascii: "h"):
                current = Point(try scanner.number() + (relative ? current.x : 0), current.y)
                elements.append(.line(current))
            case UInt8(ascii: "v"):
                current = Point(current.x, try scanner.number() + (relative ? current.y : 0))
                elements.append(.line(current))
            case UInt8(ascii: "c"):
                let first = try point()
                let second = try point()
                current = try point()
                control = second
                elements.append(.cubic(current, control1: first, control2: second))
            case UInt8(ascii: "s"):
                let first = reflected(lastControl, about: current, after: elements.last, cubic: true)
                let second = try point()
                current = try point()
                control = second
                elements.append(.cubic(current, control1: first, control2: second))
            case UInt8(ascii: "q"):
                let handle = try point()
                current = try point()
                control = handle
                elements.append(.quad(current, control: handle))
            case UInt8(ascii: "t"):
                let handle = reflected(lastControl, about: current, after: elements.last, cubic: false)
                current = try point()
                control = handle
                elements.append(.quad(current, control: handle))
            case UInt8(ascii: "a"):
                let rx = try scanner.number()
                let ry = try scanner.number()
                let rotation = try scanner.number()
                let large = try scanner.flag()
                let sweep = try scanner.flag()
                let end = try point()
                elements += arc(from: current, to: end, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep)
                current = end
            case UInt8(ascii: "z"):
                elements.append(.close)
                current = start
            default:
                throw ParseError(description: "unknown command \(Character(Unicode.Scalar(letter)))")
            }
            lastControl = control
        }
        return elements
    }

    private static func reflected(_ control: Point?, about current: Point, after element: MiniAppPathElement?, cubic: Bool) -> Point {
        let follows = switch element {
        case .cubic: cubic
        case .quad: !cubic
        default: false
        }
        guard follows, let control else { return current }
        return current + (current - control)
    }

    /// SVG arc to cubic curves (SVG 1.1 implementation notes F.6.5), at most a quarter turn each.
    private static func arc(from: Point, to: Point, rx: Double, ry: Double, rotation: Double, large: Bool, sweep: Bool) -> [MiniAppPathElement] {
        var rx = abs(rx)
        var ry = abs(ry)
        guard from != to else { return [] }
        guard rx > 0, ry > 0 else { return [.line(to)] }
        let phi = rotation * .pi / 180
        let (cosPhi, sinPhi) = (cos(phi), sin(phi))
        let dx = (from.x - to.x) / 2
        let dy = (from.y - to.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy
        let y1 = -sinPhi * dx + cosPhi * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            rx *= lambda.squareRoot()
            ry *= lambda.squareRoot()
        }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var factor = max(0, numerator / denominator).squareRoot()
        if large == sweep { factor = -factor }
        let cx1 = factor * rx * y1 / ry
        let cy1 = -factor * ry * x1 / rx
        let center = Point(cosPhi * cx1 - sinPhi * cy1 + (from.x + to.x) / 2, sinPhi * cx1 + cosPhi * cy1 + (from.y + to.y) / 2)
        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        }
        let theta = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep, delta > 0 { delta -= 2 * .pi }
        if sweep, delta < 0 { delta += 2 * .pi }
        let segments = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / Double(segments)
        let handle = 4.0 / 3 * tan(step / 4)
        func onEllipse(_ t: Double) -> Point {
            Point(center.x + rx * cos(t) * cosPhi - ry * sin(t) * sinPhi, center.y + rx * cos(t) * sinPhi + ry * sin(t) * cosPhi)
        }
        func derivative(_ t: Double) -> Point {
            Point(-rx * sin(t) * cosPhi - ry * cos(t) * sinPhi, -rx * sin(t) * sinPhi + ry * cos(t) * cosPhi)
        }
        return (0..<segments).map { index in
            let t0 = theta + step * Double(index)
            let t1 = t0 + step
            let start = onEllipse(t0)
            let end = index == segments - 1 ? to : onEllipse(t1)
            let d0 = derivative(t0)
            let d1 = derivative(t1)
            return .cubic(end, control1: Point(start.x + handle * d0.x, start.y + handle * d0.y),
                          control2: Point(end.x - handle * d1.x, end.y - handle * d1.y))
        }
    }
}

private struct PathScanner {
    let bytes: [UInt8]
    var index = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var atEnd: Bool { index >= bytes.count }

    mutating func skipSeparators() {
        while index < bytes.count, [UInt8(ascii: " "), UInt8(ascii: ","), UInt8(ascii: "\n"), UInt8(ascii: "\t"), UInt8(ascii: "\r")].contains(bytes[index]) {
            index += 1
        }
    }

    mutating func letter() -> UInt8? {
        guard index < bytes.count else { return nil }
        let byte = bytes[index] | 0x20
        guard byte >= UInt8(ascii: "a"), byte <= UInt8(ascii: "z"), byte != UInt8(ascii: "e") else { return nil }
        index += 1
        return bytes[index - 1]
    }

    mutating func flag() throws -> Bool {
        skipSeparators()
        guard index < bytes.count, bytes[index] == UInt8(ascii: "0") || bytes[index] == UInt8(ascii: "1") else {
            throw MiniAppPathElement.ParseError(description: "expected an arc flag at \(index)")
        }
        index += 1
        return bytes[index - 1] == UInt8(ascii: "1")
    }

    mutating func number() throws -> Double {
        skipSeparators()
        let start = index
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") || bytes[index] == UInt8(ascii: "+") { index += 1 }
        var digits = false
        var dot = false
        while index < bytes.count {
            let byte = bytes[index]
            if byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") {
                digits = true
            } else if byte == UInt8(ascii: "."), !dot {
                dot = true
            } else {
                break
            }
            index += 1
        }
        if digits, index < bytes.count, bytes[index] | 0x20 == UInt8(ascii: "e") {
            var next = index + 1
            if next < bytes.count, bytes[next] == UInt8(ascii: "-") || bytes[next] == UInt8(ascii: "+") { next += 1 }
            if next < bytes.count, bytes[next] >= UInt8(ascii: "0"), bytes[next] <= UInt8(ascii: "9") {
                index = next
                while index < bytes.count, bytes[index] >= UInt8(ascii: "0"), bytes[index] <= UInt8(ascii: "9") { index += 1 }
            }
        }
        guard digits, let value = Double(String(decoding: bytes[start..<index], as: UTF8.self)) else {
            throw MiniAppPathElement.ParseError(description: "expected a number at \(start)")
        }
        return value
    }
}
