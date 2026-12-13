import Foundation
import Observation
import os
import WidgetKit

@MainActor
@Observable
final class OrbitModel {
    static let shared = OrbitModel()

    private(set) var miniApps: [MiniAppManifest] = []
    private(set) var snapshot: DataSnapshot
    /// Screenshots and demos: sample data, no permission prompts (launch argument `-OrbitDemoData YES`).
    let demoMode: Bool
    let steps = StepCounter()
    /// Built-in mini-apps: not deletable, restorable after an AI edit.
    let builtins: [String: MiniAppManifest]
    let apiKeys: any APIKeyStore = KeychainAPIKeyStore()
    let aiSettings = AISettings()
    /// The default provider has a key.
    private(set) var aiReady = false
    let executor: ExecutorService

    @ObservationIgnored private let miniAppStore = MiniAppStore.shared
    @ObservationIgnored private let snapshotStore = SnapshotStore.shared
    @ObservationIgnored private let reloadPolicy = WidgetReloadPolicy()
    @ObservationIgnored private var lastReload: (snapshot: DataSnapshot, date: Date)?

    private init() {
        demoMode = UserDefaults.standard.bool(forKey: "OrbitDemoData")
        let builtinURLs = MiniAppStore.builtinURLs(in: .main)
        let bundled = Dictionary(builtinURLs.compactMap { try? MiniAppManifest.decode(Data(contentsOf: $0)) }.map { ($0.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        builtins = bundled
        miniAppStore.installBuiltins(from: builtinURLs)
        miniApps = miniAppStore.all()
        snapshot = snapshotStore.load()
        executor = ExecutorService(store: KeychainExecutorCredentialStore(),
                                   applier: MiniAppSyncApplier(store: .shared, builtinIDs: Set(bundled.keys)),
                                   clientVersion: Bundle.main.marketingVersion)
        steps.publish = { [weak self] points in self?.publish(points) }
        executor.miniAppsChanged = { [weak self] in self?.miniAppsChanged() }
        refreshAIStatus()
    }

    // MARK: Mini-apps

    /// Saves a generated or edited mini-app; the widget picker reads the store on its next query.
    /// Own mini-apps also go to Executor when "In Executor speichern" is on.
    /// `base` is the version an edit started from, so a sync that changed the mini-app meanwhile
    /// turns the save into a conflict instead of losing Executor's version.
    func save(_ manifest: MiniAppManifest, base: MiniAppManifest?) async throws {
        if builtins[manifest.id] == nil {
            try await executor.save(manifest, base: base)
        } else {
            try miniAppStore.save(manifest)
        }
        miniAppsChanged()
    }

    func delete(id: String) async throws {
        guard builtins[id] == nil else { return }
        try await executor.delete(id: id)
        miniAppsChanged()
    }

    /// Puts the bundled copy back over an AI edit of a built-in mini-app.
    func restoreBuiltin(id: String) throws {
        guard let builtin = builtins[id] else { return }
        try miniAppStore.save(builtin)
        miniAppsChanged()
    }

    func isModifiedBuiltin(_ manifest: MiniAppManifest) -> Bool {
        builtins[manifest.id].map { $0 != manifest } ?? false
    }

    private func miniAppsChanged() {
        miniApps = miniAppStore.all()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: AI

    @ObservationIgnored private var prompt: MiniAppPrompt?

    func refreshAIStatus() {
        aiReady = apiKeys.maskedKey(for: aiSettings.provider) != nil
    }

    func makeProvider(_ kind: AIProviderKind) throws -> any AIProvider {
        let prompt = try loadPrompt()
        return try AIProviderFactory(keys: apiKeys, schema: prompt.schema).provider(kind, model: aiSettings.model(for: kind))
    }

    func makeGenerator() throws -> MiniAppGenerator {
        MiniAppGenerator(provider: try makeProvider(aiSettings.provider), prompt: try loadPrompt())
    }

    private func loadPrompt() throws -> MiniAppPrompt {
        if let prompt { return prompt }
        let loaded = try MiniAppPrompt.bundled()
        prompt = loaded
        return loaded
    }

    func manifest(id: String) -> MiniAppManifest? {
        miniApps.first { $0.id == id }
    }

    /// Called at every launch, also when HealthKit wakes the app in the background.
    func launched() {
        guard !demoMode else { return }
        steps.startObserving()
    }

    func becameActive() async {
        if demoMode {
            publish(DataSnapshot.steps(6_843, at: .now))
            return
        }
        Task {
            await executor.syncIfStale()
            await executor.refreshTasks()
        }
        await steps.requestAuthorization()
        steps.startObserving()
        await steps.refresh()
        steps.startLiveUpdates()
    }

    func enteredBackground() {
        steps.stopLiveUpdates()
        reloadWidgetsIfNeeded(force: true)
    }

    private func publish(_ points: [String: DataPoint]) {
        snapshot.merge(points)
        do {
            try snapshotStore.save(snapshot)
        } catch {
            Logger.orbit.error("Saving the data snapshot failed: \(error.localizedDescription)")
        }
        reloadWidgetsIfNeeded(force: false)
    }

    private func reloadWidgetsIfNeeded(force: Bool) {
        let now = Date.now
        guard reloadPolicy.shouldReload(from: lastReload?.snapshot, at: lastReload?.date, to: snapshot, now: now, force: force) else {
            return
        }
        lastReload = (snapshot, now)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
