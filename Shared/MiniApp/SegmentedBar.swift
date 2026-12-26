import Foundation

extension MiniAppNode {
    /// One bar split into colored segments as long as their values' shares (revision 2.10).
    public struct SegmentedBar: Codable, Hashable, Sendable {
        public static let segmentCount = 1...20
        public static let heightRange: ClosedRange<Double> = 1...200
        public static let defaultHeight = 8.0
        public static let defaultSpacing = 2.0

        public struct Segment: Codable, Hashable, Sendable {
            public var value: MiniAppOperand
            public var color: MiniAppColor
            /// A template VoiceOver reads before the segment's share.
            public var label: String?
        }

        public struct Piece: Hashable, Sendable {
            public var index: Int
            public var start: Double
            public var length: Double
        }

        public var segments: [Segment]
        public var height: Double?
        public var spacing: Double?
        /// Of the bar's ends; without it they are round.
        public var cornerRadius: Double?
        public var minLength: Double?
        /// Fills the bar while no segment has a value above 0.
        public var track: MiniAppColor?
    }
}

extension MiniAppNode.SegmentedBar {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            segments: try container.decode([Segment].self, forKey: .segments),
            height: container.lenient(Double.self, forKey: .height),
            spacing: container.lenient(Double.self, forKey: .spacing),
            cornerRadius: container.lenient(Double.self, forKey: .cornerRadius),
            minLength: container.lenient(Double.self, forKey: .minLength),
            track: container.lenient(MiniAppColor.self, forKey: .track)
        )
    }

    /// Each segment's part of the sum, from 0 to 1; 0 for one without a finite value above 0.
    public func shares(in context: DataContext) -> [Double] {
        Self.shares(segments.map { context.number($0.value) })
    }

    static func shares(_ values: [Double?]) -> [Double] {
        let parts = values.map { value in if let value, value.isFinite, value > 0 { value } else { 0.0 } }
        guard let largest = parts.max(), largest > 0 else { return parts }
        // Dividing by the largest first keeps the sum of huge values finite.
        let scaled = parts.map { $0 / largest }
        let sum = scaled.reduce(0, +)
        return scaled.map { $0 / sum }
    }

    /// Where the segments with a share lie on a bar of `width` points. The gaps take at most half the bar and the
    /// minimum at most an equal part of the rest, so the segments always fill the width.
    public static func pieces(shares: [Double], width: Double, spacing: Double = defaultSpacing, minLength: Double = 0) -> [Piece] {
        let drawn = shares.indices.filter { shares[$0] > 0 }
        guard !drawn.isEmpty, width > 0 else { return [] }
        let gap = drawn.count > 1 ? min(spacing, width / 2 / Double(drawn.count - 1)) : 0
        let available = width - gap * Double(drawn.count - 1)
        let minimum = min(minLength, available / Double(drawn.count))
        var short: Set<Int> = []
        var scale = available
        while true {
            let rest = drawn.filter { !short.contains($0) }
            guard !rest.isEmpty else { break }
            scale = (available - minimum * Double(short.count)) / rest.reduce(0) { $0 + shares[$1] }
            let tooShort = rest.filter { shares[$0] * scale < minimum }
            guard !tooShort.isEmpty else { break }
            short.formUnion(tooShort)
        }
        var start = 0.0
        return drawn.map { index in
            let length = short.contains(index) ? minimum : shares[index] * scale
            defer { start += length + gap }
            return Piece(index: index, start: start, length: length)
        }
    }

    /// Where the system replaces every color with one (tinted and clear Home Screen), opacity tells segments apart.
    public static func monochromeOpacity(of index: Int, count: Int) -> Double {
        count > 1 ? 1 - 0.7 * Double(index) / Double(count - 1) : 1
    }

    /// "Anthropic 63%, OpenAI 37%": the drawn segments' labels and shares; empty when none is drawn.
    public func accessibilityText(in context: DataContext) -> String {
        zip(segments, shares(in: context)).filter { $0.1 > 0 }.map { segment, share in
            let percent = context.format(.constant(share), as: .percent)
            return segment.label.map { TextTemplate.render($0, in: context) + " " + percent } ?? percent
        }.joined(separator: ", ")
    }
}
