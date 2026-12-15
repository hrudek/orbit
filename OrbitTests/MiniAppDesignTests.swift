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

    struct Index: Decodable {
        var pages: [Expectation]
        var manifests: [Expectation]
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

    @Test func layoutAppsHaveNoDesignIssues() throws {
        #expect(MiniAppDesign.issues(in: try Fixtures.stepsManifest()) == [])
    }

    @Test func messagesNameWhatToChange() {
        #expect(MiniAppDesign.issues(inPage: #"<body><div style="width: 800px">x</div></body>"#) == [
            MiniAppDesign.Issue(severity: .error, rule: "fixed-width", path: "web.html",
                                message: "width: 800px is wider than the phone (430 pt); use max-width or a percentage"),
        ])
    }
}
