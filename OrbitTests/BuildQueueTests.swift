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
        var movedToBackground = 0
    }

    func queue(_ recorder: Recorder, missing: [Permission] = []) -> BuildQueue {
        let queue = BuildQueue()
        queue.save = { manifest, base, _ in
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

    @Test func backgroundBuildRunsThroughEveryStepAndSaves() async {
        let recorder = Recorder()
        let queue = queue(recorder, missing: [.health])
        let build = queue.enqueue(request(), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])), observer: nil)
        #expect(build.state == .writing)
        #expect(build.title == "A greeting")
        #expect(queue.background.map(\.id) == [build.id])
        await queue.task(of: build)?.value
        #expect(build.state == .done)
        #expect(build.state.stepNumber == 4)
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
        let first = queue.enqueue(request("one"), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])), observer: nil)
        let second = queue.enqueue(request("two"), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])), observer: nil)
        #expect(first.state == .writing)
        #expect(second.state == .queued)
        #expect(BuildState.writing.stepNumber == 1)
        #expect(BuildState.queued.stepNumber == nil)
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
        let build = queue.enqueue(request(), original: nil, generator: generator(provider), observer: nil)
        await queue.task(of: build)?.value
        #expect(build.failure != nil)
        #expect(recorder.saved.isEmpty)
        #expect(recorder.finished.count == 1)
        #expect(queue.background.count == 1)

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
        let build = queue.enqueue(request(), original: nil, generator: generator(provider), observer: nil)
        await queue.task(of: build)?.value
        #expect(build.failure?.contains("Weather") == true)
        #expect(build.missingData?.data == "Weather")

        let composer = MiniAppComposer(failed: build, queue: queue, existingIDs: []) { throw AIError.refused }
        #expect(composer.phase == .missingData(MissingData(data: "Weather", reason: "", suggestedKey: nil)))
        #expect(composer.instruction == "A greeting")
        #expect(queue.builds.isEmpty)
    }

    @Test func cancelStopsAndStartsTheNext() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let slow = FakeProvider([AIFixtures.manifestJSON])
        slow.delay = .seconds(30)
        let first = queue.enqueue(request("one"), original: nil, generator: generator(slow), observer: nil)
        let firstTask = queue.task(of: first)
        let second = queue.enqueue(request("two"), original: nil, generator: generator(FakeProvider([AIFixtures.manifestJSON])), observer: nil)
        queue.cancel(first)
        #expect(first.state == .cancelled)
        #expect(queue.builds.map(\.id) == [second.id])
        #expect(second.state == .writing)
        await firstTask?.value
        await queue.task(of: second)?.value
        #expect(recorder.saved.count == 1)
        #expect(recorder.finished.map(\.id) == [second.id])
    }

    @Test func aWatchedBuildSavesAndHandsTheSheetTheApp() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let composer = MiniAppComposer(original: nil, existingIDs: [], queue: queue) { [prompt] in
            MiniAppGenerator(provider: FakeProvider([AIFixtures.manifestJSON]), prompt: prompt)
        }
        composer.instruction = "Hello"
        await composer.submit()?.value
        #expect(composer.phase == .finished("hello"))
        #expect(recorder.saved.count == 1)
        #expect(recorder.finished.isEmpty)
        #expect(queue.builds.isEmpty)
    }

    @Test func aNewBuildCanStartBehindThePill() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        queue.movedToBackground = { recorder.movedToBackground += 1 }
        let composer = MiniAppComposer(original: nil, existingIDs: [], queue: queue) { [prompt] in
            MiniAppGenerator(provider: FakeProvider([AIFixtures.manifestJSON]), prompt: prompt)
        }
        composer.instruction = "Hello"
        #expect(composer.submitInBackground())
        #expect(composer.phase == .prompting)
        #expect(queue.background.count == 1)
        #expect(recorder.movedToBackground == 1)
        await queue.task(of: queue.background[0])?.value
        #expect(queue.background.first?.state == .done)
        #expect(recorder.saved.count == 1)
    }

    @Test func closingTheSheetContinuesInTheBackground() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.delay = .milliseconds(200)
        let composer = MiniAppComposer(original: nil, existingIDs: [], queue: queue) { [prompt] in
            MiniAppGenerator(provider: provider, prompt: prompt)
        }
        composer.instruction = "Hello"
        let task = composer.submit()
        #expect(queue.background.isEmpty)
        composer.sheetClosed()
        #expect(queue.background.count == 1)
        await task?.value
        #expect(queue.background.first?.state == .done)
        #expect(recorder.saved.first?.0.name == "Hello")
        #expect(composer.phase == .prompting)
    }

    @Test func reopeningASheetTakesTheBuildBack() async {
        let recorder = Recorder()
        let queue = queue(recorder)
        let provider = FakeProvider([AIFixtures.manifestJSON])
        provider.delay = .milliseconds(200)
        let build = queue.enqueue(request(), original: nil, generator: generator(provider), observer: nil)
        let composer = MiniAppComposer(watching: build, queue: queue, existingIDs: []) { throw AIError.refused }
        #expect(composer.phase == .generating)
        #expect(queue.background.isEmpty)
        await queue.task(of: build)?.value
        #expect(composer.phase == .finished("hello"))
        #expect(recorder.saved.count == 1)
    }
}
