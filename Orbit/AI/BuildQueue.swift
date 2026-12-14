import Foundation
import Observation

/// Where one mini-app build is.
enum BuildState: Equatable, Sendable {
    /// Waits for the build before it.
    case queued
    /// The model writes the manifest.
    case writing
    /// Orbit checks it against the component catalog (and sends problems back for another round).
    case validating
    /// Which data sources the new mini-app needs that Orbit may not read yet.
    case dataAccess
    /// Saving and syncing: the app exists from here on, and the person deletes it if they don't like it.
    case adding
    case done
    case failed(String)
    case cancelled

    /// The pipeline steps, for "2/4".
    static let steps: [BuildState] = [.writing, .validating, .dataAccess, .adding]

    var isRunning: Bool {
        switch self {
        case .writing, .validating, .dataAccess, .adding: true
        default: false
        }
    }

    var isActive: Bool { self == .queued || isRunning }

    /// 1-based step number while running; the step count when done.
    var stepNumber: Int? {
        if self == .done { return Self.steps.count }
        return Self.steps.firstIndex(of: self).map { $0 + 1 }
    }

    var title: String {
        switch self {
        case .queued: "Waiting"
        case .writing: "Writing the manifest"
        case .validating: "Checking against the component catalog"
        case .dataAccess: "Checking data access"
        case .adding: "Adding to Apps"
        case .done: "Ready"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }
}

/// The sheet that watches a build while it is open. Every build saves itself; a watching sheet hears about it to
/// open the new app.
@MainActor
protocol BuildObserver: AnyObject {
    func buildProgressed(_ build: MiniAppBuild)
    func buildFinished(_ build: MiniAppBuild, manifest: MiniAppManifest)
    func buildFailed(_ build: MiniAppBuild, error: any Error)
}

/// One generation of a mini-app, owned by the queue so closing its sheet never cancels it.
@MainActor
@Observable
final class MiniAppBuild: Identifiable {
    let id = UUID()
    let request: MiniAppRequest
    /// The saved mini-app being changed: the base for saving, so a sync meanwhile becomes a conflict.
    let original: MiniAppManifest?
    /// "Sleep" for an edit, a short form of the request for a new one until the manifest names it.
    private(set) var title: String
    fileprivate(set) var state = BuildState.queued
    /// The build runs on without a sheet and saves itself when done.
    fileprivate(set) var inBackground = false
    /// The saved mini-app, once done.
    fileprivate(set) var manifest: MiniAppManifest?
    /// Sources the saved mini-app reads that Orbit may not read yet.
    fileprivate(set) var missingAccess: [Permission] = []
    /// The request needs data no key provides, for a failed build.
    fileprivate(set) var missingData: MissingData?
    let startedAt = Date()
    fileprivate(set) var finishedAt: Date?

    @ObservationIgnored fileprivate let generator: MiniAppGenerator
    @ObservationIgnored fileprivate weak var observer: (any BuildObserver)?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?

    fileprivate init(request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator) {
        self.request = request
        self.original = original
        self.generator = generator
        title = original?.name ?? Self.shortTitle(request.instruction)
    }

    fileprivate func named(_ manifest: MiniAppManifest) {
        title = manifest.name
    }

    /// The first few words of the request.
    static func shortTitle(_ instruction: String) -> String {
        let words = instruction.split(whereSeparator: \.isWhitespace)
        let text = words.prefix(5).joined(separator: " ")
        return words.count > 5 ? text + " …" : text
    }

    var failure: String? {
        if case .failed(let message) = state { message } else { nil }
    }
}

/// Runs mini-app builds outside any sheet: one at a time (provider rate limits, and Apple Intelligence runs
/// one session at once), the rest wait. Every build checks data access, then saves and syncs the app: the new app is
/// the preview. A sheet watching the build then opens it; one in the background reports "ready".
@MainActor
@Observable
final class BuildQueue {
    private(set) var builds: [MiniAppBuild] = []
    @ObservationIgnored var maxConcurrent = 1

    /// Saves the app: store, widgets, Executor.
    @ObservationIgnored var save: @MainActor (MiniAppManifest, MiniAppManifest?) throws -> Void = { _, _ in }
    /// The ids saved apps use now; a new app's id is checked against them when it saves, not when it was queued.
    @ObservationIgnored var takenIDs: @MainActor () -> Set<String> = { [] }
    /// The sources a mini-app reads that Orbit may not read.
    @ObservationIgnored var missingAccess: @MainActor (MiniAppManifest) async -> [Permission] = { _ in [] }
    /// A background build finished (done or failed).
    @ObservationIgnored var finished: @MainActor (MiniAppBuild) -> Void = { _ in }
    /// Starts an iOS background task; the returned closure ends it.
    @ObservationIgnored var beginBackgroundTask: @MainActor () -> @MainActor () -> Void = { { } }
    /// A build was sent to the background (the first time is when to ask for notifications).
    @ObservationIgnored var movedToBackground: @MainActor () -> Void = {}
    /// Event names only.
    @ObservationIgnored var log: @MainActor (String) -> Void = { _ in }

    /// The builds that run, or ran, without a sheet: the home pill and the Builds list.
    var background: [MiniAppBuild] {
        builds.filter(\.inBackground)
    }

    /// Adds a build; it starts when no other is running.
    @discardableResult
    func enqueue(_ request: MiniAppRequest, original: MiniAppManifest?, generator: MiniAppGenerator,
                 observer: (any BuildObserver)?) -> MiniAppBuild {
        let build = MiniAppBuild(request: request, original: original, generator: generator)
        build.observer = observer
        build.inBackground = observer == nil
        builds.append(build)
        log("Build: queued")
        if observer == nil { movedToBackground() }
        pump()
        return build
    }

    /// The sheet closed while the build runs: it goes on in the background.
    func moveToBackground(_ build: MiniAppBuild) {
        guard build.state.isActive, builds.contains(where: { $0 === build }) else { return }
        build.observer = nil
        build.inBackground = true
        log("Build: continued in background")
        movedToBackground()
    }

    /// The sheet for a running build opened again.
    func attach(_ build: MiniAppBuild, observer: any BuildObserver) {
        guard build.state.isActive, build.state != .dataAccess, build.state != .adding else { return }
        build.observer = observer
        build.inBackground = false
    }

    func cancel(_ build: MiniAppBuild) {
        guard build.state.isActive else { return }
        build.task?.cancel()
        build.task = nil
        build.state = .cancelled
        build.observer = nil
        builds.removeAll { $0 === build }
        log("Build: cancelled")
        pump()
    }

    /// A failed background build, again from the start.
    func retry(_ build: MiniAppBuild) {
        guard case .failed = build.state else { return }
        build.missingData = nil
        build.finishedAt = nil
        build.state = .queued
        log("Build: retried")
        pump()
    }

    /// Removes a finished or failed build from the list.
    func dismiss(_ build: MiniAppBuild) {
        guard !build.state.isActive else { return }
        builds.removeAll { $0 === build }
    }

    private func pump() {
        var running = builds.filter { $0.task != nil && $0.state.isActive }.count
        for build in builds where build.state == .queued && build.task == nil {
            guard running < maxConcurrent else { break }
            running += 1
            build.state = .writing
            build.observer?.buildProgressed(build)
            build.task = Task { [weak self] in await self?.run(build) }
        }
    }

    /// The task a build runs in, for callers that wait for it.
    func task(of build: MiniAppBuild) -> Task<Void, Never>? {
        build.task
    }

    private func run(_ build: MiniAppBuild) async {
        let endBackgroundTask = beginBackgroundTask()
        defer {
            endBackgroundTask()
            if !build.state.isActive { build.task = nil }
            pump()
        }
        do {
            var manifest = try await build.generator.generate(build.request) { step in
                Task { @MainActor in
                    guard build.state == .writing || build.state == .validating else { return }
                    build.state = step == .writing ? .writing : .validating
                    build.observer?.buildProgressed(build)
                }
            }
            guard build.state.isActive else { return }
            if case .new(let existing) = build.request.target {
                MiniAppGenerator.apply(.new(existingIDs: existing.union(takenIDs())), to: &manifest)
            }
            build.named(manifest)
            build.state = .dataAccess
            build.observer?.buildProgressed(build)
            build.missingAccess = await missingAccess(manifest)
            guard build.state == .dataAccess else { return }
            build.state = .adding
            try save(manifest, build.original)
            build.manifest = manifest
            build.finishedAt = Date()
            build.state = .done
            if let observer = build.observer {
                builds.removeAll { $0 === build }
                observer.buildFinished(build, manifest: manifest)
                return
            }
            log("Build: finished in background")
            finished(build)
        } catch is CancellationError {
        } catch {
            guard build.state.isActive else { return }
            if let observer = build.observer {
                build.state = .failed(MiniAppComposer.message(for: error))
                builds.removeAll { $0 === build }
                observer.buildFailed(build, error: error)
                return
            }
            build.missingData = error as? MissingData
            build.finishedAt = Date()
            build.state = .failed(build.missingData?.message ?? MiniAppComposer.message(for: error))
            log("Build: failed in background")
            finished(build)
        }
    }
}
