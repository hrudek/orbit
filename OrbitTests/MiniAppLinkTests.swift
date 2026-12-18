import Foundation
import Testing

struct MiniAppLinkTests {
    private func node(_ json: String) throws -> MiniAppNode {
        try JSONDecoder().decode(MiniAppNode.self, from: Data(json.utf8))
    }

    @Test func decodesLiteralAndComputedLinks() throws {
        let literal = try node(#"{"type": "text", "text": "x", "link": "https://example.com"}"#)
        #expect(literal.link == .url("https://example.com"))
        let computed = try node(#"{"type": "text", "text": "x", "link": "=calendarURL(calendar.next.start)"}"#)
        guard case .computed(let expression)? = computed.link else { Issue.record("not computed"); return }
        #expect(expression.error == nil)
        let encoded = try JSONEncoder().encode(computed)
        #expect(try JSONDecoder().decode(MiniAppNode.self, from: encoded).link == computed.link)
    }

    @Test func aLinkThatIsNotTextIsUnreadable() throws {
        let decoded = try node(#"{"type": "text", "text": "x", "link": 12}"#)
        #expect(decoded.link == nil)
        #expect(decoded.unreadable == ["link"])
    }

    @Test func opensOnlyTheSchemesOpenURLOpens() {
        #expect(MiniAppLink.allowed("calshow:819102615")?.absoluteString == "calshow:819102615")
        #expect(MiniAppLink.allowed("https://example.com/a?b=c") != nil)
        #expect(MiniAppLink.allowed(" tel:+4912345 ") != nil)
        #expect(MiniAppLink.allowed("javascript:alert(1)") == nil)
        #expect(MiniAppLink.allowed("shortcuts://run-shortcut?name=x") == nil)
        #expect(MiniAppLink.allowed("file:///etc/passwd") == nil)
        #expect(MiniAppLink.allowed("https:///no-host") == nil)
        #expect(MiniAppLink.allowed("no scheme") == nil)
        #expect(MiniAppLink.allowed("https://example.com/" + String(repeating: "a", count: 2000)) == nil)
    }

    @Test func computesTheCalendarLinkOfAnEvent() {
        let start = Date(timeIntervalSinceReferenceDate: 819_102_615.5)
        let context = DataContext(snapshot: DataSnapshot(points: ["calendar.next.start": DataPoint(.date(start), updatedAt: .now)]))
        #expect(MiniAppLink(string: "=calendarURL(calendar.next.start)").url(in: context)?.absoluteString == "calshow:819102615")
        #expect(MiniAppLink(string: "=calendarURL(calendar.next2.start)").url(in: context) == nil)
        #expect(MiniAppLink(string: "='javascript:' + 'x'").url(in: context) == nil)
    }

    @Test func aSmallWidgetOpensTheFirstDrawnLink() throws {
        let layout = try node(#"""
        {"type": "vstack", "children": [
          {"type": "text", "text": "hidden", "when": "=false", "link": "https://hidden.example"},
          {"type": "text", "text": "no link"},
          {"type": "text", "text": "shown", "link": "calshow:1"},
          {"type": "text", "text": "later", "link": "https://later.example"}
        ]}
        """#)
        #expect(layout.firstLink(in: DataContext(snapshot: DataSnapshot()))?.absoluteString == "calshow:1")
    }

    @Test func widgetLinksRoundTripThroughOrbit() throws {
        let link = try #require(URL(string: "https://example.com/a?b=c&d=e#f"))
        let wrapped = OrbitShared.openURL(for: link)
        #expect(wrapped.scheme == "orbit" && wrapped.host() == "open")
        #expect(OrbitShared.linkToOpen(in: wrapped) == link)
        let calendar = try #require(URL(string: "calshow:819102615"))
        #expect(OrbitShared.linkToOpen(in: OrbitShared.openURL(for: calendar)) == calendar)
        #expect(OrbitShared.linkToOpen(in: URL(string: "orbit://open?url=javascript%3Aalert(1)")!) == nil)
        #expect(OrbitShared.linkToOpen(in: URL(string: "orbit://miniapp/x")!) == nil)
        #expect(OrbitRoute(url: wrapped) == nil)
    }
}
