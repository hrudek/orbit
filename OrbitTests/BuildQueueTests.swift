import Foundation
import Testing

@MainActor
@Suite("Build queue")
struct BuildQueueTests {
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    final class Recorder {
        var saved: [(MiniAppManifest, MiniAppManifest?)] = []
        var finished: [MiniAppBuild] = []
        var backgroundTasks = 0
        var endedTasks = 0
    }

    func queue(_ recorder: Recorder, missing: [Permission] = []) -> BuildQueue {
        let queue = BuildQueue()
        queue.save = { manifest, base, _, _ in
            recorder.saved.append((manifest, base))
            return manifest
        }
        queue.takenIDs = { Set(recorder.saved.map(\.0.id)) }
        queue.missingAccess = { _ in missing }
        queue.finished = { recorder.finished.append($0) }
        queue.beginBackgroundWork = { _, _ in
            recorder.backgroundTasks += 1
            return BuildBackgroundWork(end: { _ in recorder.endedTasks += 1 })
        }
        return queue
    }

    func request(_ text: String = "A greeting") -> MiniAppRequest {
        MiniAppRequest(instruction: text, current: nil, target: .new(existingIDs: []))
    }

    func generator(_ provider: FakeProvider) -> MiniAppGenerator {
        MiniAppGenerator(provider: provider, prompt: prompt, maxRepairs: 0)
    }

    @Test func aBuildRunsThroughEveryStepAndSaves() async {
        let recorder = Recorder()
        let queue = queue(recorder, missing: [.health])
        let build = queue.enqueue(request(), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])))
        #expect(build.state == .writing)
        #expect(build.title == "A greeting")
        #expect(queue.builds.map(\.id) == [build.id])
        await queue.task(of: build)?.value
        #expect(build.state == .done)
        #expect(build.title == "Hello")
        #expect(build.manifest?.id == "hello")
        #expect(build.missingAccess == [.health])
        #expect(recorder.saved.count == 1)
        #expect(recorder.finished.map(\.id) == [build.id])
        #expect(recorder.backgroundTasks == 1)
        #expect(recorder.endedTasks == 1)
        queue.dismiss(build)
        #expect(queue.builds.isEmpty)
    }

    @Test func buildsWaitForEachOther() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let first = queue.enqueue(request("one"), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])))
        let second = queue.enqueue(request("two"), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])))
        #expect(first.state == .writing)
        #expect(second.state == .queued)
        await queue.task(of: first)?.value
        #expect(first.state == .done)
        #expect(second.state.isActive)
        await queue.task(of: second)?.value
        #expect(second.state == .done)
        #expect(recorder.saved.count == 2)
        #expect(recorder.saved.map(\.0.id) == ["hello", "hello-2"])
    }

    @Test func failureKeepsTheBuildForRetry() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let provider = FakeProvider(["not json", AIFixtures.manifestJSON])
        let build = queue.enqueue(request(), original: nil, generator: generator(provider))
        await queue.task(of: build)?.value
        #expect(build.failure != nil)
        #expect(recorder.saved.isEmpty)
        #expect(recorder.finished.count == 1)
        #expect(queue.builds.count == 1)

        queue.retry(build)
        #expect(build.state == .writing)
        await queue.task(of: build)?.value
        #expect(build.state == .done)
        #expect(recorder.saved.count == 1)
    }

    @Test func missingDataFailsWithTheExplanation() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let provider = FakeProvider([#"{"missingData": {"data": "Weather", "reason": "", "suggestedKey": ""}}"#])
        let build = queue.enqueue(request(), original: nil, generator: generator(provider))
        await queue.task(of: build)?.value
        #expect(build.failure?.contains("Weather") == true)
    }

    @Test func cancelStopsAndStartsTheNext() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let first = queue.enqueue(request("one"), original: nil, generator: generator(slow))
        let firstTask = queue.task(of: first)
        let second = queue.enqueue(request("two"), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])))
        queue.cancel(first)
        #expect(first.state == .cancelled)
        #expect(queue.builds.map(\.id) == [second.id])
        #expect(second.state == .writing)
        await firstTask?.value
        await queue.task(of: second)?.value
        #expect(recorder.saved.count == 1)
        #expect(recorder.finished.map(\.id) == [second.id])
    }
    @Test func aCancelledRunNeverSavesItsApp() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .milliseconds(50)
        slow.ignoresCancellation = true
        let build = queue.enqueue(request(), original: nil, generator: generator(slow))
        let task = queue.task(of: build)
        queue.cancel(build)
        await task?.value
        #expect(build.state == .cancelled)
        #expect(recorder.saved.isEmpty && recorder.finished.isEmpty)
    }

    @Test func everyBuildIsAnnouncedOnce() {
        let queue = queue(Recorder())
        var announced = 0
        queue.enqueued = { announced += 1 }
        let build = queue.enqueue(request(), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])))
        #expect(announced == 1)
        queue.cancel(build)
    }

    @Test func aBuildWithAPendingPublicationLeadsToItsDraftAndNeverPublishesTwice() async throws {
        let phone = FakePhone()
        let publisher = phone.publisher()
        let queue = queue(Recorder())
        queue.save = { app, _, _, id in try await publisher.publishNew(app, id: id).manifest }
        queue.hasDraft = { phone.operations.load($0) != nil }
        phone.server.failBefore[ExecutorAppsClient.Tool.deployedSource] = .network("offline")
        let provider = FakeProvider([AIFixtures.manifestJSON, AIFixtures.manifestJSON])
        let build = queue.enqueue(request(), original: nil, generator: generator(provider))
        await queue.task(of: build)?.value
        #expect(build.failure != nil)
        #expect(phone.operations.all().map(\.id) == [build.id])
        queue.retry(build)
        #expect(build.failure != nil && queue.task(of: build) == nil)

        let resumed = await publisher.resumeAll()
        #expect(resumed.map(\.draft) == [build.id])
        #expect(phone.server.apps.count == 1)
        queue.published(build.id, try MiniAppManifest.decode(Data(AIFixtures.manifestJSON.utf8)))
        #expect(build.state == .done)
    }

    @Test func aRestoredBuildWithADraftIsNotWrittenAgain() async throws {
        let queue = queue(Recorder())
        let store = MemoryBuildStore()
        store.records = [BuildRecord(id: UUID(), instruction: "steps", title: "steps", route: .orbit, startedAt: .now)]
        queue.store = store
        queue.hasDraft = { _ in true }
        queue.makeGenerator = {
            Issue.record("wrote the app again")
            throw CancellationError()
        }
        queue.restore()
        let build = try #require(queue.builds.first)
        queue.resume(build)
        await queue.task(of: build)?.value
        #expect(build.failure?.contains("not published yet") == true)
    }
}
