#if os(iOS)
import Foundation
import Testing

/// Apple-only: runs the App Intent (project.yml's OrbitTests target).
@MainActor
struct RefreshQueriesIntentTests {
    static let app = #"""
    {"formatVersion": 2, "id": "refresh-queries-intent", "name": "Usage", "symbol": "star", "tint": "blue", "version": 1,
     "dataBindings": ["query.usage.percent"], "queries": {"usage": {"source": "executor", "path": "tools.usage.read"}},
     "state": {"costs": {"kind": "flag"}},
     "widgets": {"tapToggle": "costs", "systemSmall": {"type": "text", "text": "{query.usage.percent}"}}}
    """#

    @Test(.timeLimit(.minutes(1))) func eachTapFlipsTheFlagWhileTheFetchHangs() async throws {
        let app = try MiniAppManifest.decode(Data(Self.app.utf8)), states = MiniAppStateStore.shared
        try MiniAppStore.shared.save(app)
        let (fetches, fetching) = AsyncStream<String>.makeStream()
        var hanging: [CheckedContinuation<Void, Never>] = []
        RefreshQueriesIntent.fetch = { app in
            await withCheckedContinuation {
                hanging.append($0)
                fetching.yield(app.id)
            }
        }
        defer {
            RefreshQueriesIntent.fetch = { _ in }
            try? MiniAppStore.shared.delete(id: app.id)
            states.remove(app.id)
        }
        var started = fetches.makeAsyncIterator()
        var taps: [Task<Void, any Error>] = []
        for flipped in [true, false] {
            taps.append(Task { _ = try await RefreshQueriesIntent(app: app.id).perform() })
            #expect(await started.next() == app.id)
            #expect(states.load(app.id).values["costs"] == .flag(flipped))
        }
        hanging.forEach { $0.resume() }
        for tap in taps { try await tap.value }
        #expect(states.load(app.id).values["costs"] == .flag(false))
    }
}
#endif
