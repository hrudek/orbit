import Foundation
import Testing

@MainActor
struct ExecutorQueryFetcherTests {
    let store = ExecutorQueryStore(url: Fixtures.temporaryDirectory().appending(path: "executor-queries.json"))

    @Test func fetchesDueQueriesOnceAndKeepsValuesOnFailure() async throws {
        let manifest = try ExecutorQueryFixtures.manifest()
        let fake = FakeExecutor([.value(ExecutorQueryFixtures.mailResult)])
        var now = Fixtures.date("2026-12-18T09:00:00Z")
        let fetcher = ExecutorQueryFetcher(store: store, timeout: .seconds(2), clock: { now }, caller: { fake })
        #expect(await fetcher.fetch([manifest, manifest]))
        #expect(fake.calls.count == 1)
        #expect(fake.calls.first?.path == "tools.inbox.important")
        #expect(fake.calls.first?.input == ["max": 5])
        let key = try #require(manifest.parsedQueries["mails"] as? ExecutorQuery).cacheKey
        #expect(fetcher.results[key]?.rows.count == 4)
        #expect(store.load() == fetcher.results)

        now = now.addingTimeInterval(10 * 60)
        #expect(await fetcher.fetch([manifest]) == false)
        #expect(fake.calls.count == 1)

        now = now.addingTimeInterval(25 * 60)
        #expect(await fetcher.fetch([manifest]))
        #expect(fake.calls.count == 2)
        let failed = try #require(fetcher.results[key])
        #expect(failed.rows.count == 4)
        #expect(failed.updated == Fixtures.date("2026-12-18T09:00:00Z"))
        #expect(failed.error != nil)
        #expect(ExecutorQueryFetcher(store: store, caller: { nil }).results == fetcher.results)
    }

    @Test func approvalClearsTheValuesAndIsCancelledNotLooped() async throws {
        let manifest = try ExecutorQueryFixtures.manifest()
        let approval = ExecutorApproval(requestID: "r1", message: "Allow?", approvalURL: nil)
        let fake = FakeExecutor([.approvalRequired(approval), .approvalRequired(approval)])
        let fetcher = ExecutorQueryFetcher(store: store, timeout: .seconds(2), clock: { Fixtures.date("2026-12-18T09:00:00Z") }, caller: { fake })
        #expect(await fetcher.fetch([manifest]))
        #expect(fake.calls.count == 1)
        #expect(fake.resumed.map(\.1) == [.cancel])
        let result = try #require(fetcher.results.values.first)
        #expect(result.rows.isEmpty)
        #expect(result.updated == nil)
        #expect(result.error?.contains("approval") == true)
    }

    @Test func withoutExecutorTheErrorSaysSoAndUnusedResultsAreDropped() async throws {
        let manifest = try ExecutorQueryFixtures.manifest()
        let fetcher = ExecutorQueryFetcher(store: store, timeout: .seconds(2), clock: { .now }, caller: { nil })
        #expect(await fetcher.fetch([manifest]))
        #expect(fetcher.results.values.first?.error == "Orbit is not connected to Executor")
        #expect(await fetcher.fetch([]))
        #expect(fetcher.results.isEmpty)
    }
}

@MainActor
struct ExecutorQueryBackgroundTests {
    @Test func aColdBackgroundFetchChangesOnlyTheExecutorQueryValues() async throws {
        let now = Fixtures.date("2026-12-18T09:00:00Z")
        let app = try ExecutorQueryFixtures.manifest(String(ExecutorQueryFixtures.mails.dropLast()) + #", "shifts": {"source": "calendar"}}"#)
        let stored = DataSnapshot(points: [
            "calendar.next.title": DataPoint(.text("Zahnarzt"), updatedAt: now),
            "reminders.open.count": DataPoint(.number(3), updatedAt: now),
            "query@inbox.shifts.count": DataPoint(.number(2), updatedAt: now),
            "query@inbox.shifts.1.title": DataPoint(.text("Früh"), updatedAt: now),
            "query@inbox.mails.count": DataPoint(.number(1), updatedAt: now),
            "query@inbox.mails.1.subject": DataPoint(.text("Old"), updatedAt: now),
            "query@inbox.mails.2.subject": DataPoint(.text("Older"), updatedAt: now),
        ])
        var snapshot = stored
        let provider = SystemDataProvider(readers: FakeReaders(), cacheStore: SystemDataCacheStore(url: Fixtures.temporaryDirectory().appending(path: "system-data.json")),
                                          calendar: QueryFixtures.calendar, clock: { now })
        provider.apps = { [app] }
        provider.storedQueries = { snapshot.points }
        provider.publish = { snapshot.replace($0) }
        let fake = FakeExecutor([.value(["messages": [["subject": "Invoice", "from": ["name": "Anna"]]]])])
        provider.executorQueries = ExecutorQueryFetcher(store: ExecutorQueryStore(url: Fixtures.temporaryDirectory().appending(path: "q.json")),
                                                        timeout: .seconds(2), clock: { now }, caller: { fake })
        await provider.refreshExecutorQueries()
        #expect(snapshot.points["query@inbox.mails.1.subject"]?.value == .text("Invoice"))
        #expect(snapshot.points["query@inbox.mails.count"]?.value == .number(1))
        #expect(snapshot.points["query@inbox.mails.2.subject"] == nil)
        for key in ["calendar.next.title", "reminders.open.count", "query@inbox.shifts.count", "query@inbox.shifts.1.title"] {
            #expect(snapshot.points[key] == stored.points[key], "\(key)")
        }
    }
}

struct ExecutorQueryMCPResultTests {
    @Test func mcpResultsReadAsTheirStructuredContentOrTheJSONInTheirText() throws {
        let github: JSONValue = ["content": [["type": "text", "text": #"[{"name":"main","protected":false}]"#]]]
        #expect(try ExecutorQueryFetcher.mcpUnwrapped(github) == [["name": "main", "protected": false]])
        let structured: JSONValue = ["content": [["type": "text", "text": "2 mails"]], "structuredContent": ["count": 2]]
        #expect(try ExecutorQueryFetcher.mcpUnwrapped(structured) == ["count": 2])
        #expect(try ExecutorQueryFetcher.mcpUnwrapped(["content": [["type": "text", "text": "plain"]]]) == .string("plain"))
        let own: JSONValue = ["content": "a field of the tool's own result", "count": 1]
        #expect(try ExecutorQueryFetcher.mcpUnwrapped(own) == own)
        #expect(throws: ExecutorError.self) { try ExecutorQueryFetcher.mcpUnwrapped(["content": [["type": "text", "text": "rate limited"]], "isError": true]) }
    }
}
