import Foundation

enum TapTargets {
    static let minimum: CGFloat = 44

    static func enlarged(_ frames: [CGRect], in bounds: CGRect) -> [CGRect] {
        let reach = frames.map { grown($0, within: bounds) }
        return frames.indices.map { index in
            var room = bounds
            for other in frames.indices where other != index && reach[index].intersects(reach[other]) {
                room = room.intersection(share(of: frames[index], beside: frames[other], in: bounds))
            }
            return fitted(frames[index], in: room)
        }
    }

    private static func grown(_ frame: CGRect, within bounds: CGRect) -> CGRect {
        frame.insetBy(dx: min(0, frame.width - minimum), dy: min(0, frame.height - minimum)).intersection(bounds)
    }

    private static func share(of frame: CGRect, beside other: CGRect, in bounds: CGRect) -> CGRect {
        let across = max(other.minX - frame.maxX, frame.minX - other.maxX)
        let along = max(other.minY - frame.maxY, frame.minY - other.maxY)
        guard max(across, along) >= 0 else { return bounds }
        if along >= across {
            let below = frame.midY < other.midY
            let middle = below ? (frame.maxY + other.minY) / 2 : (other.maxY + frame.minY) / 2
            return CGRect(x: bounds.minX, y: below ? bounds.minY : middle, width: bounds.width,
                          height: below ? middle - bounds.minY : bounds.maxY - middle)
        }
        let left = frame.midX < other.midX
        let middle = left ? (frame.maxX + other.minX) / 2 : (other.maxX + frame.minX) / 2
        return CGRect(x: left ? bounds.minX : middle, y: bounds.minY,
                      width: left ? middle - bounds.minX : bounds.maxX - middle, height: bounds.height)
    }

    private static func fitted(_ frame: CGRect, in room: CGRect) -> CGRect {
        let (x, width) = span(frame.minX, frame.width, room.minX, room.maxX)
        let (y, height) = span(frame.minY, frame.height, room.minY, room.maxY)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func span(_ start: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> (CGFloat, CGFloat) {
        guard length < minimum else { return (start, length) }
        let before = max(0, start - low), after = max(0, high - start - length)
        let missing = min(minimum - length, before + after)
        let lead = min(before, max(missing / 2, missing - after))
        return (start - lead, length + missing)
    }
}
