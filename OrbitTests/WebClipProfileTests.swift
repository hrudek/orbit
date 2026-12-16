import Foundation
import Testing

struct WebClipProfileTests {
    private let icon = Data([137, 80, 78, 71])

    private func payloads(_ id: String, _ label: String) throws -> [[String: Any]] {
        let data = try WebClipProfile.data(id: id, label: label, icon: icon)
        var format = PropertyListSerialization.PropertyListFormat.binary
        let plist = try PropertyListSerialization.propertyList(from: data, format: &format)
        #expect(format == .xml)
        let profile = try #require(plist as? [String: Any])
        let content = try #require(profile["PayloadContent"] as? [[String: Any]])
        #expect(content.count == 1)
        return [profile, try #require(content.first)]
    }

    @Test func serializesRemovableWebClip() throws {
        let label = "Food & Drink <🍏>"
        let payloads = try payloads("food-2", label)
        #expect(payloads[0]["PayloadType"] as? String == "Configuration")
        let clip = payloads[1]
        #expect(clip["PayloadType"] as? String == "com.apple.webClip.managed")
        #expect(clip["Label"] as? String == label)
        #expect(clip["Icon"] as? Data == icon)
        #expect(clip["URL"] as? String == "orbit://app/food-2")
        for key in ["IsRemovable", "Precomposed", "FullScreen"] {
            #expect(clip[key] as? Bool == true)
        }
    }

    @Test func renamingReplacesOnlyTheSameApp() throws {
        let original = try payloads("steps", "Steps")
        let renamed = try payloads("steps", "Walk")
        let other = try payloads("walk", "Walk")
        for key in ["PayloadIdentifier", "PayloadUUID"] {
            let ids = try original.map { try #require($0[key] as? String) }
            #expect(ids[0] != ids[1])
            #expect(ids == renamed.compactMap { $0[key] as? String })
            #expect(Set(ids).isDisjoint(with: other.compactMap { $0[key] as? String }))
            if key == "PayloadUUID" { #expect(ids.allSatisfy { UUID(uuidString: $0) != nil }) }
        }
    }

    @Test(arguments: ["", "-app", "a/b", "foo?x", "Steps", String(repeating: "a", count: 65)])
    func rejectsInvalidIDs(_ id: String) {
        #expect(throws: MiniAppFormatError.invalidID(id)) {
            try WebClipProfile.data(id: id, label: "App", icon: icon)
        }
    }

    @Test @MainActor func prefersSafariAndFallsBackOnlyIfNeeded() async {
        let download = WebClipDownload(profile: icon)
        let endpoint = "127.0.0.1:49152\(download.path)"
        for acceptedScheme in ["x-safari-http", "http", "neither"] {
            var attempts: [String] = []
            let opened = await download.open(port: 49152) { url in
                attempts.append(url.absoluteString)
                return url.scheme == acceptedScheme
            }
            #expect(opened == (acceptedScheme != "neither"))
            var expected = ["x-safari-http://\(endpoint)"]
            if acceptedScheme != "x-safari-http" { expected.append("http://\(endpoint)") }
            #expect(attempts == expected)
        }
    }

    @Test func servesOnlyTheFirstMatchingRequest() throws {
        let profile = try WebClipProfile.data(id: "water", label: "Water", icon: icon)
        var download = WebClipDownload(profile: profile)
        let path = download.path
        #expect(path != WebClipDownload(profile: profile).path)
        func request(_ line: String) -> Data { Data("\(line) HTTP/1.1\r\nHost: localhost\r\n\r\n".utf8) }
        #expect(download.response(to: request("GET /")) == nil)
        #expect(download.response(to: request("POST \(path)")) == nil)
        let data = download.response(to: request("GET \(path)"))
        let response = try #require(data)
        let split = try #require(response.range(of: Data("\r\n\r\n".utf8)))
        let headers = String(decoding: response[..<split.lowerBound], as: UTF8.self)
        #expect(headers.contains("Content-Type: application/x-apple-aspen-config"))
        #expect(headers.contains("Content-Length: \(profile.count)"))
        #expect(response[split.upperBound...] == profile)
        #expect(download.response(to: request("GET \(path)")) == nil)
    }
}
