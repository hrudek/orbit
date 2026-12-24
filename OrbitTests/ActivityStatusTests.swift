import Foundation
import Testing

struct ActivityStatusTests {
    private func item(_ kind: ActivityStatus.Kind, _ title: String = "x", _ target: ActivityStatus.Target = .executor) -> ActivityStatus.Item {
        ActivityStatus.Item(kind: kind, title: title, target: target)
    }

    @Test func theMostUrgentItemLeadsAndTheRestIsCounted() throws {
        #expect(ActivityStatus([]) == nil)
        let status = try #require(ActivityStatus([item(.new), item(.ready), item(.waiting, "first"), item(.waiting, "second"), item(.active)]))
        #expect(status.item.title == "first" && status.others == 4)
        #expect(try #require(ActivityStatus([item(.waiting), item(.signIn)])).item.kind == .signIn)
    }

    @Test func oneBuildOpensItselfAndSeveralOpenTheList() throws {
        let id = UUID()
        #expect(try #require(ActivityStatus([item(.active, "a", .build(id))])).target == .build(id))
        #expect(try #require(ActivityStatus([item(.active, "a", .build(id)), item(.ready, "b", .build(UUID()))])).target == .builds)
        #expect(try #require(ActivityStatus([item(.signIn), item(.active, "a", .build(id))])).target == .executor)
    }
}
