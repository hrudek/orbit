import Foundation
import Observation

/// State of one "New mini-app" or "Edit with AI" sheet: prompt, the build it watches, its failure. The build
/// itself runs in the `BuildQueue` and saves the app when done, so closing the sheet while it runs sends it to the
/// background instead of cancelling it. Opening the finished app is the caller's job.
@MainActor
@Observable
final class MiniAppComposer: Identifiable, BuildObserver {
    enum Phase: Equatable {
        case prompting
        case generating
        /// The build saved the app with this id: open it.
        case finished(String)
        case failed(String)
        /// No data key provides what the request needs.
        case missingData(MissingData)
        /// T3 Code builds it: the sheet closes and the pill shows the build.
        case handedOff
    }

    let id = UUID()
    /// The saved mini-app being changed; nil for a new one.
    let original: MiniAppManifest?
    var instruction = ""
    private(set) var phase = Phase.prompting
    /// The running build this sheet shows.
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

    /// Opens the sheet again for a build that runs in the background.
    convenience init(watching build: MiniAppBuild, queue: BuildQueue, existingIDs: Set<String>,
                     makeGenerator: @escaping @MainActor () throws -> MiniAppGenerator) {
        self.init(original: build.original, existingIDs: existingIDs, queue: queue, makeGenerator: makeGenerator)
        instruction = build.request.instruction
        self.build = build
        phase = .generating
        queue.attach(build, observer: self)
    }

    /// Shows a background build that failed, so the person sees why and can change the request.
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

    /// Starts a build. The returned task ends when its result is applied or dropped.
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
        // Routed to T3 Code at once: it already runs behind the pill.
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

    /// Starts a build without a sheet: the home pill shows it.
    @discardableResult
    func submitInBackground() -> Bool {
        guard submit() != nil else { return false }
        return continueInBackground()
    }

    /// "Continue in background", or the sheet closed while building: the build goes on and saves itself.
    /// Returns false when there was nothing to hand over.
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

    /// The sheet went away: a running build continues in the background.
    func sheetClosed() {
        if !continueInBackground() { cancel() }
    }

    /// "Build with T3 Code instead" while Orbit writes it.
    var canSwitchToT3: Bool {
        guard phase == .generating, let build else { return false }
        return build.route == .orbit && queue.canSwitch(build)
    }

    func switchToT3() {
        guard canSwitchToT3, let build else { return }
        queue.switchRoute(build)
    }

    /// Back from an error to the prompt.
    func back() {
        phase = .prompting
    }

    // MARK: BuildObserver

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

    /// Paused in the background: the sheet lets go, the pill offers to resume.
    func buildPaused(_ build: MiniAppBuild) {
        buildHandedOff(build)
    }

    /// "Retry" after a failure: the same request again.
    func retry() {
        guard case .failed = phase else { return }
        phase = .prompting
        submit()
    }

    static func message(for error: any Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        return "Die App konnte nicht erstellt werden: \(error.localizedDescription)"
    }
}
