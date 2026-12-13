import Foundation
import Observation

/// State of one "Neue Mini-App" or "Mit KI ändern" sheet: prompt, cancellable generation, preview
/// of the draft, follow-up changes. Saving is the caller's job.
@MainActor
@Observable
final class MiniAppComposer: Identifiable {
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

    @ObservationIgnored private let existingIDs: Set<String>
    @ObservationIgnored private let makeGenerator: @MainActor () throws -> MiniAppGenerator
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The generation whose result counts; a cancelled or superseded one finishes unseen.
    @ObservationIgnored private var run: UUID?

    init(original: MiniAppManifest?, existingIDs: Set<String>, makeGenerator: @escaping @MainActor () throws -> MiniAppGenerator) {
        self.original = original
        self.existingIDs = existingIDs
        self.makeGenerator = makeGenerator
    }

    var canSubmit: Bool {
        phase != .generating && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Starts a generation. The returned task ends when its result is applied or dropped.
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
        let run = UUID()
        self.run = run
        let task = Task { [weak self] in
            do {
                let manifest = try await generator.generate(request)
                self?.finish(manifest, run: run)
            } catch is CancellationError {
            } catch let missing as MissingData {
                self?.report(missing, run: run)
            } catch {
                self?.fail(error, run: run)
            }
        }
        self.task = task
        return task
    }

    func cancel() {
        task?.cancel()
        task = nil
        run = nil
        if phase == .generating {
            phase = draft == nil ? .prompting : .preview
        }
    }

    /// "Ändern…": describe a change to the draft.
    func refine() {
        instruction = ""
        phase = .prompting
    }

    /// Back from an error or from "Ändern…" without sending.
    func back() {
        phase = draft == nil ? .prompting : .preview
    }

    private func finish(_ manifest: MiniAppManifest, run: UUID) {
        guard run == self.run, phase == .generating else { return }
        draft = manifest
        instruction = ""
        phase = .preview
        task = nil
        self.run = nil
    }

    private func report(_ missing: MissingData, run: UUID) {
        guard run == self.run, phase == .generating else { return }
        phase = .missingData(missing)
        task = nil
        self.run = nil
    }

    private func fail(_ error: any Error, run: UUID) {
        guard run == self.run, phase == .generating else { return }
        phase = .failed(Self.message(for: error))
        task = nil
        self.run = nil
    }

    static func message(for error: any Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        return "Die Mini-App konnte nicht erstellt werden: \(error.localizedDescription)"
    }
}
