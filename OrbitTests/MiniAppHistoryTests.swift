import Foundation
import Testing

struct MiniAppHistoryTests {
    let directory = Fixtures.temporaryDirectory()

    var history: MiniAppHistory {
        MiniAppHistory(directory: directory)
    }

    func version(_ number: Int) throws -> MiniAppManifest {
        var manifest = try Fixtures.stepsManifest()
        manifest.version = number
        manifest.summary = "Version \(number)"
        return manifest
    }

    @Test func keepsTheNewestFiveNewestFirst() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        for number in 1...7 {
            try history.record(version(number), at: Date(timeIntervalSince1970: Double(number)))
        }
        #expect(history.entries(id: "steps").map(\.manifest.version) == [7, 6, 5, 4, 3])
    }

    @Test func restoreSavesTheOldVersionAsTheNextOne() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try history.record(version(1), at: Date(timeIntervalSince1970: 1))
        try history.record(version(2), at: Date(timeIntervalSince1970: 2))
        let current = try version(3)

        let entry = try #require(history.entries(id: "steps").last)
        let restored = MiniAppHistory.restoring(entry, over: current)
        #expect(restored.id == current.id)
        #expect(restored.version == 4)
        #expect(restored.summary == "Version 1")

        try history.swap(entry, for: current, at: Date(timeIntervalSince1970: 3))
        #expect(history.entries(id: "steps").map(\.manifest.summary) == ["Version 3", "Version 2"])
    }

    @Test func restoringFromAFullHistoryKeepsFiveEntries() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        for number in 1...5 {
            try history.record(version(number), at: Date(timeIntervalSince1970: Double(number)))
        }
        let entry = try #require(history.entries(id: "steps").first { $0.manifest.version == 3 })
        try history.swap(entry, for: version(6), at: Date(timeIntervalSince1970: 6))
        #expect(history.entries(id: "steps").map(\.manifest.version) == [6, 5, 4, 2, 1])
    }

    @Test func deleteRemovesTheHistory() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try history.record(version(1))
        try history.delete(id: "steps")
        #expect(history.entries(id: "steps").isEmpty)
        #expect(history.entries(id: "../escape").isEmpty)
    }
}
