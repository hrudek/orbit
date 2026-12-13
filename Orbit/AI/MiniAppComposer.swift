import Foundation
import Observation

/// State of one "New mini-app" or "Edit with AI" sheet: prompt, the build it watches, preview of the draft,
/// follow-up changes. The build itself runs in the `BuildQueue`, so closing the sheet while it runs sends it
/// to the background instead of cancelling it. Saving a previewed draft is the caller's job.
@MainActor
@Observable
final class MiniAppComposer: Identifiable, BuildObserver {
    enum Phase: Equatable {
        case prompting
        case generating
        case preview
        case failed(String)
        /// No data key provides what the request needs.
        case missingData(MissingData)
    }

    let id = UUID()
    /// The saved mini-app being changed; nil for a new one.
    let original: MiniAppManifest?
    var instruction = ""
    private(set) var phase = Phase.prompting
    private(set) var draft: MiniAppManifest?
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

    var canSubmit: Bool {
        phase != .generating && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Starts a build. The returned task ends when its result is applied or dropped.
    @discardableResult
    func submit() -> Task<Void, Never>? {
        guard canSubmit else { return nil }
        let request = MiniAppRequest(
            instruction: instruction.trimmingCharacters(in: .whitespacesAndNewlines),
            current: draft ?? original,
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
        self.build = build
        return queue.task(of: build)
    }

    func cancel() {
        if let build { queue.cancel(build) }
        build = nil
        if phase == .generating {
            phase = draft == nil ? .prompting : .preview
        }
    }

    /// "Continue in background", or the sheet closed while building: the build goes on and saves itself.
    /// Returns false when there was nothing to hand over.
    @discardableResult
    func continueInBackground() -> Bool {
        guard phase == .generating, let build else { return false }
        queue.moveToBackground(build)
        self.build = nil
        phase = draft == nil ? .prompting : .preview
        return true
    }

    /// The sheet went away: a running build continues in the background.
    func sheetClosed() {
        if !continueInBackground() { cancel() }
    }

    /// "Change…": describe a change to the draft.
    func refine() {
        instruction = ""
        phase = .prompting
    }

    /// Back from an error or from "Change…" without sending.
    func back() {
        phase = draft == nil ? .prompting : .preview
    }

    // MARK: BuildObserver

    func buildProgressed(_ build: MiniAppBuild) {}

    func buildFinished(_ build: MiniAppBuild, manifest: MiniAppManifest) {
        guard build === self.build, phase == .generating else { return }
        draft = manifest
        instruction = ""
        phase = .preview
        self.build = nil
    }

    func buildFailed(_ build: MiniAppBuild, error: any Error) {
        guard build === self.build, phase == .generating else { return }
        if let missing = error as? MissingData {
            phase = .missingData(missing)
        } else {
            phase = .failed(Self.message(for: error))
        }
        if instruction.isEmpty { instruction = build.request.instruction }
        self.build = nil
    }

    static func message(for error: any Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        return "Die Mini-App konnte nicht erstellt werden: \(error.localizedDescription)"
    }
}
