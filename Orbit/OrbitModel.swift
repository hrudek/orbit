import AppIntents
import Foundation
import Observation
import os
import WebKit
import WidgetKit

@MainActor
@Observable
final class OrbitModel {
    static let shared = OrbitModel()

    private(set) var miniApps: [MiniAppManifest] = []
    private(set) var shortcuts: [AppShortcut] = []
    private(set) var pins = AppPins()
    private(set) var board: BoardState
    private(set) var arrivals: Set<String> = []
    private(set) var snapshot: DataSnapshot
    private(set) var settings: [String: MiniAppSettings]
    let demoMode: Bool
    let steps = StepCounter()
    let health = HealthAccess()
    let systemData: SystemDataProvider
    let permissions: DataPermissions
    let watch = WatchStatus()
    let apiKeys: any APIKeyStore
    let aiSettings = AISettings()
    let modelCache: AIModelCache
    private(set) var aiProvider: AIProviderKind?
    let executor: ExecutorService
    let actions: ActionRunner
    let builds = BuildQueue()

    @ObservationIgnored private let miniAppStore = MiniAppStore.shared
    @ObservationIgnored private let settingsStore = MiniAppSettingsStore.shared
    @ObservationIgnored private let shortcutStore = ShortcutStore.shared
    @ObservationIgnored private let snapshotStore = SnapshotStore.shared
    @ObservationIgnored private let reloadPolicy = WidgetReloadPolicy()
    @ObservationIgnored private var lastReload: (snapshot: DataSnapshot, date: Date)?

    private init() {
        demoMode = UserDefaults.standard.bool(forKey: "OrbitDemoData")
        apiKeys = demoMode ? DemoAI.keys : KeychainAPIKeyStore()
        modelCache = demoMode ? DemoAI.modelCache() : AIModelCache()
        var wiped = false
        if demoMode {
            miniAppStore.installDemoMiniApps()
        } else {
            wiped = LegacyWipe.standard.run()
            OrbitAppStore.shared.reconcile()
        }
        let stored = miniAppStore.all()
        miniApps = stored
        shortcuts = shortcutStore.all()
        // Reads the old pins before AppPinStore can write its own defaults.
        board = demoMode ? BoardStore.demo(apps: stored) : BoardStore().load(apps: stored)
        pins = demoMode ? AppPinStore.demo : AppPinStore().load(migrating: stored)
        snapshot = snapshotStore.load()
        settings = settingsStore.all()
        executor = ExecutorService(store: KeychainExecutorCredentialStore(), clientVersion: Bundle.main.marketingVersion)
        let live = LiveSystemDataReaders(health: health)
        let readers: any SystemDataReading = demoMode ? DemoSystemDataReaders() : live
        systemData = SystemDataProvider(readers: readers)
        permissions = DataPermissions(readers: readers)
        actions = ActionRunner(demoMode: demoMode)
        steps.publish = { [weak self] points in self?.publish(points) }
        health.publish = { [weak self] points, answered in self?.publish(points, replacing: answered) }
        systemData.publish = { [weak self] sources in self?.publish(sources) }
        systemData.apps = { [weak self] in self?.miniApps ?? [] }
        systemData.calendars = { [weak self] in self?.settings[$0]?.calendars }
        systemData.storedQueries = { [weak self] in self?.snapshot.points ?? [:] }
        health.apps = { [weak self] in self?.miniApps ?? [] }
        health.publishQueries = { [weak self] inputs in
            self?.systemData.health = inputs
            self?.systemData.recompute()
        }
        if !demoMode {
            systemData.executorQueries = ExecutorQueryFetcher { [weak self] in self?.executor.queryCaller() }
            systemData.queriesFetched = { [weak self] in self?.reloadWidgetsIfNeeded(force: true) }
        }
        executor.miniAppsChanged = { [weak self] in
            guard let self else { return }
            let known = Set(miniApps.map(\.id))
            miniAppsChanged()
            arrivals.formUnion(miniApps.map(\.id).filter { !known.contains($0) })
        }
        actions.healthWritten = { [weak self] spec, params in self?.healthWritten(spec, params) }
        actions.stateChanged = { _ in WidgetCenter.shared.reloadAllTimelines() }
        actions.prune(keeping: Set(miniApps.map(\.id)))
        live.requestHealth = { [weak self] in await self?.requestHealthAccess() }
        configureBuilds()
        refreshAIStatus()
        watch.start()
        sendToWatch()
        loadAppIcons()
        if wiped { Task { await removeWebsiteData(keeping: miniApps) } }
    }

    private func removeWebsiteData(keeping apps: [MiniAppManifest]) async {
        let keep = Set(apps.map(WebAppDocument.dataStoreID(for:)))
        for id in await WKWebsiteDataStore.allDataStoreIdentifiers where !keep.contains(id) {
            try? await WKWebsiteDataStore.remove(forIdentifier: id)
        }
    }

    func publish(_ manifest: MiniAppManifest, base: MiniAppManifest?, baseVersion: OrbitEditBase?) async throws -> MiniAppManifest {
        let installed = try await executor.publish(manifest, base: base, baseVersion: baseVersion)
        arrivals.remove(installed.id)
        return installed
    }

    private var localApps: LocalApps {
        LocalApps(miniApps: miniAppStore, deployments: .shared)
    }

    func isLocal(_ id: String) -> Bool {
        localApps.owns(id)
    }

    func installLocal(_ manifest: MiniAppManifest) throws -> MiniAppManifest {
        guard !demoMode else { throw DemoUnavailable() }
        let app = try localApps.install(manifest)
        miniAppsChanged()
        return app
    }

    func delete(id: String) async throws {
        guard !demoMode else { throw DemoUnavailable() }
        if isLocal(id) {
            try localApps.delete(id: id)
        } else {
            try await executor.delete(id: id)
        }
        pins.remove(.miniApp(id))
        savePins()
        if settings[id] != nil { saveSettings(MiniAppSettings(), for: id) }
        miniAppsChanged()
        Task { await removeWebsiteData(keeping: miniApps) }
    }

    func updateBoard(_ change: (inout BoardState) -> Void) {
        var changed = board
        change(&changed)
        guard changed != board else { return }
        board = changed
        if !demoMode { BoardStore().save(changed) }
    }

    /// Detached from the caller, so a refresh gesture that ends early does not count as a failed sync.
    func syncNow() async {
        guard !demoMode, executor.isConnected else { return }
        await Task { await executor.sync() }.value
    }

    func viewedLibrary() {
        arrivals = []
    }

    func saveSettings(_ new: MiniAppSettings, for id: String) {
        do {
            try settingsStore.save(new, for: id)
        } catch {
            Logger.orbit.error("Saving the settings of \(id, privacy: .public) failed: \(error.localizedDescription)")
            return
        }
        settings = settingsStore.all()
        if !demoMode { systemData.recompute() }
        WidgetCenter.shared.reloadAllTimelines()
        sendToWatch()
        NotificationCenter.default.post(name: .orbitMiniAppSettingsChanged, object: nil)
    }

    var reservedMiniAppIDs: Set<String> {
        Set(miniApps.map(\.id))
    }

    var launcherApps: [LauncherApp] {
        LauncherApp.all(miniApps: miniApps, shortcuts: shortcuts)
    }

    func pinnedApps(_ place: PinPlace) -> [LauncherApp] {
        pins.apps(place, miniApps: miniApps, shortcuts: shortcuts)
    }

    func shortcut(id: String) -> AppShortcut? {
        shortcuts.first { $0.id == id }
    }

    func saveShortcut(_ shortcut: AppShortcut, pin place: PinPlace? = nil) throws {
        try shortcutStore.save(shortcut)
        shortcuts = shortcutStore.all()
        loadAppIcons()
        if let place {
            try pin(.shortcut(shortcut.id), to: place)
        }
    }

    private func loadAppIcons() {
        guard !demoMode else { return }
        AppIconCache.shared.load(shortcuts)
    }

    func searchAppIcons(_ query: String) async throws -> [AppStoreIcon.App] {
        guard !demoMode else { return [] }
        return try await AppIconCache.shared.search(query)
    }

    func deleteShortcut(id: String) throws {
        try shortcutStore.delete(id: id)
        shortcuts = shortcutStore.all()
        pins.remove(.shortcut(id))
        updateBoard { $0.remove(.shortcut(id)) }
        savePins()
    }

    func pin(_ ref: PinRef, to place: PinPlace) throws {
        try pins.pin(ref, to: place, miniApps: miniApps)
        savePins()
    }

    func unpin(_ ref: PinRef, from place: PinPlace) {
        pins.unpin(ref, from: place)
        savePins()
    }

    private func savePins() {
        guard !demoMode else { return }
        AppPinStore().save(pins)
    }

    private func miniAppsChanged() {
        let old = miniApps
        miniApps = miniAppStore.all()
        updateBoard { $0.catalogChanged(from: old, to: miniApps) }
        arrivals.formIntersection(miniApps.map(\.id))
        OrbitAppShortcuts.updateAppShortcutParameters()
        let pinned = pins
        pins.removeWidgetOnly(miniApps)
        if pins != pinned { savePins() }
        actions.prune(keeping: Set(miniApps.map(\.id)))
        WidgetCenter.shared.reloadAllTimelines()
        sendToWatch()
        Task { await readHealth() }
        if !demoMode { Task { await systemData.refresh() } }
        Task { await builds.checkArrivals() }
    }

    private func sendToWatch() {
        watch.send(WatchPayload(miniApps: miniApps, snapshot: snapshot))
    }

    private var boundKeys: Set<String> {
        Set(miniApps.flatMap(\.dataBindings))
    }

    func requestHealthAccess() async {
        await health.requestAccess(thenRead: boundKeys)
        health.observe(boundKeys)
        await steps.refresh()
    }

    func requestHealthRecordAccess() async {
        await health.requestRecordAccess(thenRead: boundKeys)
        health.observe(boundKeys)
    }

    func healthNotice(for manifest: MiniAppManifest) -> HealthNotice? {
        guard !demoMode else { return nil }
        return HealthNotice.notice(for: manifest, state: health.state, recordsRequested: health.recordsRequested,
                                   readKeys: health.readKeys,
                                   context: DataContext(snapshot: snapshot))
    }

    private func healthWritten(_ spec: ActionSpec, _ params: [String: ActionValue]) {
        guard demoMode else {
            Task { await health.refresh(boundKeys) }
            return
        }
        guard let write = spec.health, let amount = params[write.param]?.number else { return }
        let key = "health.\(write.typeID).today"
        let current = DataContext(snapshot: snapshot).value(for: key)?.number ?? 0
        publish([key: DataPoint(.number(current + amount * write.scale), updatedAt: .now)])
    }

    private func readHealth() async {
        guard !demoMode else { return }
        await health.updateState()
        health.observe(boundKeys)
        await health.refresh(boundKeys)
    }

    @ObservationIgnored private var prompt: MiniAppPrompt?

    func refreshAIStatus() {
        aiProvider = try? factory().resolve(aiSettings.provider).get()
    }

    func makeProvider(_ kind: AIProviderKind) throws -> any AIProvider {
        try factory().provider(kind, model: aiSettings.model(for: kind))
    }

    func makeGenerator() throws -> MiniAppGenerator {
        let kind = try factory().resolve(aiSettings.provider).get()
        let onDevice = kind == .appleIntelligence
        return MiniAppGenerator(provider: try makeProvider(kind), prompt: try loadPrompt(), maxRepairs: onDevice ? 1 : 2,
                                webApps: !onDevice, executorTools: executor.toolSearch(), renderProbe: WebRenderProbe())
    }

    func makeChatEngine(fast: Bool = false) throws -> any ChatEngine {
        let data = OrbitChatData(model: self)
        if demoMode { return DemoChat.engine(data: data) }
        let kind = try factory().resolve(aiSettings.provider).get()
        let name = fast ? fastModel(for: kind) : aiSettings.model(for: kind)
        return try factory().chatEngine(kind, model: name, data: data, executor: executor.chatTools())
    }

    func fastModel(for kind: AIProviderKind) -> String {
        aiSettings.fastModel(for: kind, fallback: kind.fastModel(in: modelCache.entry(for: kind)?.models ?? []))
    }

    func readChatData(_ keys: [String]) async -> (readings: [DataReading], context: DataContext) {
        let known = keys.filter { DataCatalog.binding(for: $0) != nil }
        if demoMode {
            if snapshot.points[DataKey.stepsToday] == nil { publish(DataSnapshot.steps(6_843, at: .now)) }
        } else {
            await health.updateState()
            await health.refresh(Set(known))
            if known.contains(where: { $0.hasPrefix("health.steps.") }) { await steps.refresh() }
            systemData.recompute()
        }
        await permissions.refresh()
        let context = DataContext(snapshot: snapshot)
        return (ChatData.read(keys, context: context, access: permissions.access), context)
    }

    var onDeviceAvailability: OnDeviceAvailability {
        AIProviderFactory.systemModel.availability
    }

    func refreshModels(_ kind: AIProviderKind) async throws -> [AIModelInfo] {
        let models = demoMode ? DemoAI.models : try await factory().modelListing(kind).models()
        modelCache.store(models, for: kind)
        return models
    }

    private func factory() throws -> AIProviderFactory {
        AIProviderFactory(keys: apiKeys, schema: try loadPrompt().schema)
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

    func launched() {
        guard !demoMode else { return }
        OrbitAppShortcuts.updateAppShortcutParameters()
        steps.startObserving()
        Task { await readHealth() }
    }

    func becameActive() async {
        if demoMode {
            publish(DemoSystemDataReaders.weather(at: .now))
            publish(DataSnapshot.steps(6_843, at: .now))
            if snapshot.points["health.dietaryWater.today"] == nil {
                publish(["health.dietaryWater.today": DataPoint(.number(1_250), updatedAt: .now)])
            }
            await permissions.refresh()
            return
        }
        builds.becameActive()
        Task {
            await executor.syncIfStale()
            if !executor.discovery.isReady(executor.codingAgent) { await executor.detect() }
            await executor.retryCleanups()
        }
        steps.startObserving()
        await steps.refresh()
        steps.startLiveUpdates()
        await readHealth()
        await permissions.refresh()
        await systemData.refresh()
        systemData.startLiveUpdates()
    }

    func dataAccessChanged() async {
        guard !demoMode else { return }
        await readHealth()
        await systemData.refresh()
        systemData.startLiveUpdates()
    }

    func enteredBackground() {
        steps.stopLiveUpdates()
        systemData.stopLiveUpdates()
        reloadWidgetsIfNeeded(force: true)
        if !demoMode { QueryRefreshTask.schedule(miniApps) }
    }

    private func publish(_ points: [String: DataPoint], replacing answered: Set<String> = []) {
        let changed = snapshot.replace(answered, with: points)
        snapshotChanged()
        if changed.contains(where: { $0 != DataKey.stepsUpdated && WebDataSource.isHealthKey($0) }) {
            NotificationCenter.default.post(name: .orbitHealthDataChanged, object: nil)
        }
    }

    private func publish(_ sources: [SystemDataKey.Source: [String: DataPoint]]) {
        snapshot.replace(sources)
        snapshotChanged()
    }

    private func snapshotChanged() {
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
        sendToWatch()
    }
}

struct OrbitChatData: ChatDataSource {
    let model: OrbitModel

    func read(_ keys: [String]) async -> [DataReading] {
        await model.readChatData(keys).readings
    }

    func toolResult(_ readings: [DataReading]) async -> String {
        ChatData.toolResult(readings, context: DataContext(snapshot: await model.snapshot))
    }
}

struct DemoUnavailable: LocalizedError {
    var errorDescription: String? { "Not available with demo data." }
}

private enum DemoAI {
    static let keys: any APIKeyStore = {
        let store = MemoryAPIKeyStore()
        try? store.setKey("sk-ant-demo-0000000000000000", for: .anthropic)
        return store
    }()

    static let models = [
        AIModelInfo(id: "claude-opus-5-5", displayName: "Claude Opus 5.5", createdAt: nil),
        AIModelInfo(id: "claude-sonnet-5-5", displayName: "Claude Sonnet 5.5", createdAt: nil),
        AIModelInfo(id: "claude-haiku-5-5", displayName: "Claude Haiku 5.5", createdAt: nil),
        AIModelInfo(id: "claude-fable-5-2", displayName: "Claude Fable 5.2", createdAt: nil),
    ]

    static func modelCache() -> AIModelCache {
        let cache = AIModelCache(defaults: UserDefaults(suiteName: "dev.rudek.orbit.demo") ?? .standard)
        cache.store(models, for: .anthropic)
        return cache
    }
}

private final class MemoryAPIKeyStore: APIKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [AIProviderKind: String] = [:]

    func key(for provider: AIProviderKind) throws -> String? { lock.withLock { keys[provider] } }
    func setKey(_ key: String, for provider: AIProviderKind) throws { lock.withLock { keys[provider] = key } }
    func deleteKey(for provider: AIProviderKind) throws { lock.withLock { keys[provider] = nil } }
}

extension Notification.Name {
    static let orbitHealthDataChanged = Notification.Name("OrbitHealthDataChanged")
    static let orbitMiniAppSettingsChanged = Notification.Name("OrbitMiniAppSettingsChanged")
}

extension OrbitModel: WebHealth {
    var access: HealthAccessState { demoMode ? .requested : health.state }

    func read(_ keys: Set<String>) async -> DataContext {
        if demoMode {
            if snapshot.points[DataKey.stepsToday] == nil { publish(DataSnapshot.steps(6_843, at: .now)) }
        } else {
            await health.updateState()
            await health.refresh(keys)
            health.observe(keys)
            if keys.contains(where: { $0.hasPrefix("health.steps.") }) { await steps.refresh() }
        }
        return DataContext(snapshot: snapshot)
    }

    func requestAccess() async {
        guard !demoMode else { return }
        await requestHealthAccess()
    }
}
