import Foundation
import Testing

/// The design check runs the fixtures in docs/fixtures/design, shared with the Executor app's tests.
struct MiniAppDesignTests {
    struct Expectation: Decodable, Sendable, CustomTestStringConvertible {
        var file: String
        var errors: [String]
        var warnings: [String]

        var testDescription: String { file }
    }

    struct Generated: Decodable, Sendable, CustomTestStringConvertible {
        var name: String
        var prefix: String
        var `repeat`: String
        var suffix: String
        var minUtf8Bytes: Int
        var maxMilliseconds: Int
        var errors: [String]
        var warnings: [String]

        var testDescription: String { name }

        /// prefix + repeat × n + suffix with the smallest n that reaches minUtf8Bytes, {i} replaced by the repeat's index.
        var page: String {
            var page = prefix
            var bytes = prefix.utf8.count + suffix.utf8.count
            var index = 0
            while bytes < minUtf8Bytes {
                let part = `repeat`.replacingOccurrences(of: "{i}", with: String(index))
                page += part
                bytes += part.utf8.count
                index += 1
            }
            return page + suffix
        }
    }

    struct Index: Decodable {
        var pages: [Expectation]
        var manifests: [Expectation]
        var generated: [Generated]
    }

    static func index() throws -> Index {
        try JSONDecoder().decode(Index.self, from: Data(contentsOf: Fixtures.docURL("fixtures/design/cases.json")))
    }

    static func rules(_ issues: [MiniAppDesign.Issue], _ severity: MiniAppDesign.Severity) -> [String] {
        issues.filter { $0.severity == severity }.map(\.rule)
    }

    @Test(arguments: try index().pages)
    func page(_ expected: Expectation) throws {
        var manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("fixtures/manifests/v2-web-minimal.json")))
        manifest.web?.html = try String(contentsOf: Fixtures.docURL("fixtures/design/\(expected.file)"), encoding: .utf8)
        #expect(MiniAppValidator.issues(in: manifest) == [])
        let issues = MiniAppDesign.issues(in: manifest)
        #expect(Self.rules(issues, .error) == expected.errors)
        #expect(Self.rules(issues, .warning) == expected.warnings)
        #expect(issues.allSatisfy { $0.path == "web.html" })
    }

    @Test(arguments: try index().manifests)
    func example(_ expected: Expectation) throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("../\(expected.file)")))
        let issues = MiniAppDesign.issues(in: manifest)
        #expect(Self.rules(issues, .error) == expected.errors)
        #expect(Self.rules(issues, .warning) == expected.warnings)
    }

    @Test(arguments: try index().generated)
    func largeAdversarialPage(_ expected: Generated) {
        let page = expected.page
        var issues: [MiniAppDesign.Issue] = []
        let elapsed = ContinuousClock().measure { issues = MiniAppDesign.issues(inPage: page) }
        #expect(elapsed < .milliseconds(expected.maxMilliseconds), "\(elapsed)")
        #expect(Self.rules(issues, .error) == expected.errors)
        #expect(Self.rules(issues, .warning) == expected.warnings)
    }

    @Test func layoutAppsHaveNoDesignIssues() throws {
        #expect(MiniAppDesign.issues(in: try Fixtures.stepsManifest()) == [])
    }

    @Test func messagesNameWhatToChange() {
        #expect(MiniAppDesign.issues(inPage: #"<body><div style="width: 800px">x</div></body>"#) == [
            MiniAppDesign.Issue(severity: .warning, rule: "fixed-width", path: "web.html",
                                message: "width: 800px is wider than the phone (430 pt); add max-width: 100% or use a percentage"),
        ])
    }
}
