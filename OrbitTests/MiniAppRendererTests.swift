#if canImport(SwiftUI)
import Foundation
import SwiftUI
import Testing

/// Apple-only: needs SwiftUI to lay out views (project.yml's OrbitTests target).
@MainActor
struct MiniAppRendererTests {
    /// Records the layout priority SwiftUI reports for each subview.
    private final class Priorities: @unchecked Sendable {
        var values: [Double] = []
    }

    private struct Probe: Layout {
        let priorities: Priorities

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            priorities.values = subviews.map(\.priority)
            return CGSize(width: 100, height: 100)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for subview in subviews { subview.place(at: bounds.origin, proposal: .unspecified) }
        }
    }

    private func priorities(_ json: String) throws -> [Double] {
        let node = try JSONDecoder().decode(MiniAppNode.self, from: Data(json.utf8))
        let priorities = Priorities()
        let context = DataContext(snapshot: DataSnapshot(points: ["weather.condition": DataPoint(.text("Rain"), updatedAt: .now)]))
        let probe = Probe(priorities: priorities)
        _ = ImageRenderer(content: probe { NodeView(node: node, context: context) }).cgImage
        return priorities.values
    }

    @Test func layoutPriorityIsOnlySetWhenGiven() throws {
        #expect(try priorities(#"{"type": "text", "text": "a"}"#) == [0])
        #expect(try priorities(#"{"type": "text", "text": "a", "layoutPriority": 3}"#) == [3])
        let choice = #"{"type": "switch", "value": "weather.condition", "cases": {"Rain": {"type": "text", "text": "a", "layoutPriority": 5}}}"#
        #expect(try priorities(choice) == [5])
    }
}
#endif
