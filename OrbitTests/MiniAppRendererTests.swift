#if canImport(SwiftUI)
import Foundation
import SwiftUI
import Testing

/// Apple-only: needs SwiftUI to lay out views (project.yml's OrbitTests target).
@MainActor
struct MiniAppRendererTests {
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

    #if os(iOS)
    @Test func aTapInAWidgetDrawnByTheAppRunsThroughTheHandler() throws {
        let node = try JSONDecoder().decode(MiniAppNode.self, from: Data(#"{"type": "text", "text": "Calendar", "link": "calshow:1"}"#.utf8))
        var taps: [MiniAppTap] = []
        let view = NodeView(node: node, context: DataContext(snapshot: DataSnapshot(points: [:])))
            .environment(\.miniAppOpensLinks, true)
            .environment(\.miniAppTapHandler, MiniAppTapHandler { taps.append($0) })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        window.layoutIfNeeded()
        let button = try #require(Self.button(in: window))
        #expect(button.accessibilityActivate())
        #expect(taps == [.open(try #require(URL(string: "calshow:1")))])
    }

    private static func button(in element: NSObject) -> NSObject? {
        if element.accessibilityTraits.contains(.button) { return element }
        let children = (element.accessibilityElements as? [NSObject] ?? []) + ((element as? UIView)?.subviews ?? [])
        return children.lazy.compactMap(button).first
    }

    @Test func widgetLinksOpenThemselvesNotOrbit() async throws {
        let calendar = try #require(URL(string: "calshow:819102615"))
        #expect(OpenLinkIntent.openAppWhenRun == false)
        _ = try await OpenLinkIntent(url: calendar).perform()
        await #expect(throws: URLError.self) {
            _ = try await OpenLinkIntent(url: URL(string: "javascript:alert(1)")!).perform()
        }
    }
    #endif
}
#endif
