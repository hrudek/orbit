import Foundation
import Testing

struct GatewayBriefTests {
    private func planBriefs() throws -> [String] {
        let plan = try String(contentsOf: Fixtures.docURL("plans/redesign-gateway.md"), encoding: .utf8)
        return plan.components(separatedBy: "```text\n").dropFirst().map { $0.components(separatedBy: "\n```")[0] }
    }

    @Test func bothBriefsAreThePlannedTextWithTheIdeaVerbatim() throws {
        let idea = "Show `my` \"next\" meeting\nand <how long> I have"
        let briefs = try planBriefs()
        #expect(GatewayBrief.file.text(for: "  \(idea)\n") == briefs[0].replacingOccurrences(of: "<idea>", with: idea))
        #expect(GatewayBrief.deploy(slug: nil).text(for: idea) == briefs[1].replacingOccurrences(of: "<idea>", with: idea))
    }

    @Test func anEditNamesTheAppAndItsSource() {
        let lines = GatewayBrief.deploy(slug: "orbit-water").text(for: "Bigger ring").split(separator: "\n")
        #expect(lines[1] == "Edit the existing Executor app `orbit-water`. Read its current Git source first, preserve its identity and files, and commit against the current base.")
        #expect(lines.last == "Bigger ring")
        #expect(!lines.contains { $0.contains("Create a new") })
    }
}
