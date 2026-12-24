import Foundation
import Observation

@MainActor
@Observable
final class MiniAppComposer: Identifiable, BuildObserver {
    enum Phase: Equatable {
        case prompting
        case generating
        case finished(String)
        case failed(String)
        case missingData(MissingData)
        case handedOff
    }

    let id = UUID()
    let original: MiniAppManifest?
    var instruction = ""
    private(set) var phase = Phase.prompting
    private(set) var build: MiniAppBuild?

    @ObservationIgnored private let existingIDs: Set<String>
    @ObservationIgnored private let makeGenerator: @MainActor () throws -> MiniAppGenerator
    @ObservationIgnored let queue: BuildQueue

    init(original: MiniAppManifest?, existingIDs: Set<String>, queue: BuildQueue = BuildQueue(),
         makeGenerator: @escaping @MainActor () throws -> MiniAppGenerator) {
        self.original = original
        self.existingIDs = existingIDs
        self.queue = queue
        self.makeGenerator = makeGenerator
    }

    convenience init(watching build: MiniAppBuild, queue: BuildQueue, existingIDs: Set<String>,
                     makeGenerator: @escaping @MainActor () throws -> MiniAppGenerator) {
        self.init(original: build.original, existingIDs: existingIDs, queue: queue, makeGenerator: makeGenerator)
        instruction = build.request.instruction
        self.build = build
        phase = .generating
        queue.attach(build, observer: self)
    }

    convenience init(failed build: MiniAppBuild, queue: BuildQueue, existingIDs: Set<String>,
                     makeGenerator: @escaping @MainActor () throws -> MiniAppGenerator) {
        self.init(original: build.original, existingIDs: existingIDs, queue: queue, makeGenerator: makeGenerator)
        instruction = build.request.instruction
        if let missing = build.missingData {
            phase = .missingData(missing)
        } else {
            phase = .failed(build.failure ?? "")
        }
        queue.dismiss(build)
    }

    var canSubmit: Bool {
        phase != .generating && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @discardableResult
    func submit() -> Task<Void, Never>? {
        guard canSubmit else { return nil }
        let request = MiniAppRequest(
            instruction: instruction.trimmingCharacters(in: .whitespacesAndNewlines),
            current: original,
            target: original.map { .replace(id: $0.id, version: $0.version) } ?? .new(existingIDs: existingIDs))
        let generator: MiniAppGenerator
        do {
            generator = try makeGenerator()
        } catch {
            phase = .failed(Self.message(for: error))
            return nil
        }
        phase = .generating
        let build = queue.enqueue(request, original: original, generator: generator, observer: self)
        if build.state == .handedOff {
            phase = .handedOff
        } else {
            self.build = build
        }
        return queue.task(of: build)
    }

    func cancel() {
        if let build { queue.cancel(build) }
        build = nil
        if phase == .generating {
            phase = .prompting
        }
    }

    @discardableResult
    func submitInBackground() -> Bool {
        guard submit() != nil else { return false }
        return continueInBackground()
    }

    @discardableResult
    func continueInBackground() -> Bool {
        if phase == .handedOff {
            phase = .prompting
            return true
        }
        guard phase == .generating, let build else { return false }
        queue.moveToBackground(build)
        self.build = nil
        phase = .prompting
        return true
    }

    func sheetClosed() {
        if !continueInBackground() { cancel() }
    }

    func back() {
        phase = .prompting
    }

    func buildProgressed(_ build: MiniAppBuild) {}

    func buildFinished(_ build: MiniAppBuild, manifest: MiniAppManifest) {
        guard build === self.build, phase == .generating else { return }
        phase = .finished(manifest.id)
        self.build = nil
    }

    func buildFailed(_ build: MiniAppBuild, error: any Error) {
        guard build === self.build, phase == .generating else { return }
        if let missing = error as? MissingData {
            phase = .missingData(missing)
        } else {
            phase = .failed(build.failure ?? Self.message(for: error))
        }
        if instruction.isEmpty { instruction = build.request.instruction }
        self.build = nil
    }

    func buildHandedOff(_ build: MiniAppBuild) {
        guard build === self.build, phase == .generating else { return }
        phase = .handedOff
        self.build = nil
    }

    func buildPaused(_ build: MiniAppBuild) {
        buildHandedOff(build)
    }

    func retry() {
        guard case .failed = phase else { return }
        phase = .prompting
        submit()
    }

    static func message(for error: any Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        return "Couldn't build the app: \(error.localizedDescription)"
    }
}
