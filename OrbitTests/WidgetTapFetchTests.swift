import Foundation
import Testing

@MainActor
struct WidgetTapFetchTests {
    static let start = Fixtures.date("2026-12-18T09:00:00Z")
    static let other = #"{"mails": {"source": "executor", "path": "tools.other.list"}}"#

    let directory = Fixtures.temporaryDirectory()
    var store: ExecutorQueryStore { ExecutorQueryStore(url: directory.appending(path: "queries.json")) }

    func provider(_ apps: [MiniAppManifest], _ fake: FakeExecutor?, now: @escaping () -> Date = { start }) -> SystemDataProvider {
        let provider = SystemDataProvider(readers: FakeReaders(), cacheStore: SystemDataCacheStore(url: directory.appending(path: "system-data.json")),
                                          calendar: QueryFixtures.calendar, clock: now)
        provider.apps = { apps }
        provider.executorQueries = ExecutorQueryFetcher(store: store, timeout: .seconds(2), clock: now, caller: { fake })
        return provider
    }

    static func result(_ subject: String) -> ExecutorToolResult {
        .value(["messages": [["subject": .string(subject)]]])
    }

    func subject(_ app: MiniAppManifest) throws -> DataValue? {
        try stored(app).rows.first?["subject"]
    }

    func stored(_ app: MiniAppManifest) throws -> ExecutorQueryResult {
        let query = try #require(app.parsedQueries["mails"] as? ExecutorQuery)
        return try #require(store.load()[query.cacheKey])
    }

    @Test func aTapFetchesOnlyTheTappedAppBeforeItIsDueAndThenReloads() async throws {
        let app = try ExecutorQueryFixtures.manifest()
        let other = try QueryFixtures.manifest(id: "other", queries: Self.other, widget: ExecutorQueryFixtures.mailsWidget)
        let fake = FakeExecutor([Self.result("Old"), Self.result("Old"), Self.result("New")])
        var now = Self.start
        let provider = provider([app, other], fake, now: { now })
        await provider.refreshExecutorQueries()
        #expect(fake.calls.count == 2)

        var atReload: DataValue?
        provider.queriesFetched = { atReload = try? subject(app) }
        now = now.addingTimeInterval(60)
        await provider.tapFetch(of: app)?.value
        #expect(fake.calls.count == 3)
        #expect(fake.calls.last?.path == "tools.inbox.important")
        #expect(atReload == .text("New"))
        #expect(try stored(app).updated == now)
        #expect(try stored(other).updated == Self.start)
    }

    @Test func withoutExecutorQueriesATapFetchesNothing() throws {
        let app = try QueryFixtures.manifest(id: "inbox", queries: #"{"shifts": {"source": "calendar"}}"#,
                                             widget: #"{"type": "text", "text": "{query.shifts.count}"}"#)
        let fake = FakeExecutor([])
        #expect(provider([app], fake).tapFetch(of: app) == nil)
        #expect(fake.calls.isEmpty)
    }

    @Test func aFailedOrSignedOutTapKeepsTheValuesAndTheNextRegularFetch() async throws {
        let app = try ExecutorQueryFixtures.manifest()
        await provider([app], FakeExecutor([Self.result("Old")])).refreshExecutorQueries()
        for fake in [FakeExecutor([]), nil] {
            let provider = provider([app], fake, now: { Self.start.addingTimeInterval(60) })
            await provider.tapFetch(of: app)?.value
            let result = try stored(app)
            #expect(result.rows.first?["subject"] == .text("Old"))
            #expect(result.error != nil)
            #expect(result.attempted == Self.start)
        }
    }

    @Test func aSlowServerTimesOutAndKeepsTheValues() async throws {
        let app = try ExecutorQueryFixtures.manifest()
        let fake = FakeExecutor([Self.result("Old"), Self.result("Late")])
        let provider = provider([app], fake)
        await provider.refreshExecutorQueries()
        fake.beforeCall = { try? await Task.sleep(for: .seconds(600)) }
        await provider.tapFetch(of: app, timeout: .milliseconds(20))?.value
        #expect(try subject(app) == .text("Old"))
        #expect(try stored(app).error == "Executor did not answer in time")
    }

    @Test func aTapStopsWaitingWhileTheFetchGoesOn() async throws {
        let app = try ExecutorQueryFixtures.manifest()
        let fake = FakeExecutor([Self.result("New")]), gate = Gate()
        fake.beforeCall = { await gate.wait() }
        let provider = provider([app], fake)
        var reloads = 0
        let backgroundTimeEnded = Gate()
        var held = 0
        provider.queriesFetched = { reloads += 1 }
        provider.holdBackgroundTime = {
            held += 1
            return { held -= 1; Task { await backgroundTimeEnded.open() } }
        }
        await provider.widgetTapped(app, wait: .milliseconds(20))
        #expect(reloads == 0 && held == 1)
        await gate.open()
        await backgroundTimeEnded.wait()
        #expect(reloads == 1 && held == 0)
        #expect(try subject(app) == .text("New"))
    }

    @Test func tapsDuringAFetchJoinItAndALaterTapFetchesAgain() async throws {
        let app = try ExecutorQueryFixtures.manifest()
        let fake = FakeExecutor([Self.result("First"), Self.result("Second")]), gate = Gate()
        fake.beforeCall = { await gate.wait() }
        let provider = provider([app], fake)
        let first = try #require(provider.tapFetch(of: app))
        for _ in 0..<5 { #expect(provider.tapFetch(of: app) == first) }
        await gate.open()
        await first.value
        #expect(fake.calls.count == 1)
        await provider.tapFetch(of: app)?.value
        #expect(fake.calls.count == 2)
        #expect(try subject(app) == .text("Second"))
    }

    @Test func aRegularFetchThatStartedEarlierDoesNotReplaceTheTapsResult() async throws {
        let app = try ExecutorQueryFixtures.manifest()
        let fake = FakeExecutor([Self.result("Tap"), Self.result("Regular")]), gate = Gate(), started = Gate()
        fake.beforeCall = { await started.open(); await gate.wait() }
        var now = Self.start
        let provider = provider([app], fake, now: { now })
        let regular = Task { await provider.refreshExecutorQueries() }
        await started.wait()
        fake.beforeCall = nil
        now = now.addingTimeInterval(5)
        await provider.tapFetch(of: app)?.value
        await gate.open()
        await regular.value
        #expect(fake.calls.count == 2)
        #expect(try subject(app) == .text("Tap"))
    }
}
