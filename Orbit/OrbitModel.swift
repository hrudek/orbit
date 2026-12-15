import Foundation
import Observation
import os
import UIKit
import WidgetKit

@MainActor
@Observable
final class OrbitModel {
    static let shared = OrbitModel()

    private(set) var miniApps: [MiniAppManifest] = []
    /// Earlier versions of each mini-app; `historyRevision` makes views read them again after a change.
    private let history = MiniAppHistory.shared
    private var historyRevision = 0
    private let deleted = DeletedMiniApps.shared
    /// Apps deleted on this phone that can be restored, newest first; none with the id of an installed app.
    private(set) var deletedApps: [DeletedMiniApps.Entry] = []
    /// Shortcuts that open other installed apps, on this phone (Executor does not sync them yet).
    private(set) var shortcuts: [AppShortcut] = []
    /// Mini-apps and shortcuts pinned to the dock and to the sidebar, on this phone.
    private(set) var pins = AppPins()
    private(set) var snapshot: DataSnapshot
    /// Screenshots and demos: sample data, no permission prompts (launch argument `-OrbitDemoData YES`).
    let demoMode: Bool
    let steps = StepCounter()
    let health = HealthAccess()
    let systemData: SystemDataProvider
    let permissions: DataPermissions
    let watch = WatchStatus()
    let apiKeys: any APIKeyStore
    let aiSettings = AISettings()
    let modelCache: AIModelCache
    /// Who generates: the default provider, Apple Intelligence without a key, nil when neither can.
    private(set) var aiProvider: AIProviderKind?
    let executor: ExecutorService
    /// Runs mini-app actions and keeps their on-device state.
    let actions: ActionRunner
    /// Mini-app builds, outside any sheet's lifetime.
    let builds = BuildQueue()

    @ObservationIgnored private let miniAppStore = MiniAppStore.shared
    @ObservationIgnored private let shortcutStore = ShortcutStore.shared
    @ObservationIgnored private let snapshotStore = SnapshotStore.shared
    @ObservationIgnored private let reloadPolicy = WidgetReloadPolicy()
    @ObservationIgnored private var lastReload: (snapshot: DataSnapshot, date: Date)?

    private init() {
        demoMode = UserDefaults.standard.bool(forKey: "OrbitDemoData")
        apiKeys = demoMode ? DemoAI.keys : KeychainAPIKeyStore()
        modelCache = demoMode ? DemoAI.modelCache() : AIModelCache()
        LegacyBuiltins.migrate(store: miniAppStore, syncState: .shared)
        if demoMode {
            miniAppStore.installDemoMiniApps()
        } else {
            WebAppSample.installIfNeeded(store: miniAppStore)
        }
        let stored = miniAppStore.all()
        miniApps = stored
        shortcuts = shortcutStore.all()
        pins = demoMode ? AppPinStore.demo : AppPinStore().load(migrating: stored)
        snapshot = snapshotStore.load()
        executor = ExecutorService(store: KeychainExecutorCredentialStore(), applier: MiniAppSyncApplier(store: .shared),
                                   clientVersion: Bundle.main.marketingVersion)
        let live = LiveSystemDataReaders(health: health)
        let readers: any SystemDataReading = demoMode ? DemoSystemDataReaders() : live
        systemData = SystemDataProvider(readers: readers)
        permissions = DataPermissions(readers: readers)
        actions = ActionRunner(demoMode: demoMode)
        steps.publish = { [weak self] points in self?.publish(points) }
        health.publish = { [weak self] points, covered in self?.publish(points, replacing: covered) }
        systemData.publish = { [weak self] sources in self?.publish(sources) }
        executor.miniAppsChanged = { [weak self] in self?.miniAppsChanged() }
        actions.healthWritten = { [weak self] spec, params in self?.healthWritten(spec, params) }
        actions.stateChanged = { _ in WidgetCenter.shared.reloadAllTimelines() }
        actions.prune(keeping: Set(miniApps.map(\.id)))
        live.requestHealth = { [weak self] in await self?.requestHealthAccess() }
        configureBuilds()
        refreshAIStatus()
        watch.start()
        sendToWatch()
        loadAppIcons()
    }

    // MARK: Mini-apps

    /// Saves a generated or edited mini-app; the widget picker reads the store on its next query.
    /// Own mini-apps also go to Executor when "In Executor speichern" is on.
    /// `base` is the version an edit started from, so a sync that changed the mini-app meanwhile
    /// turns the save into a conflict instead of losing Executor's version.
    /// The version it replaces goes to the app's history first, so "Restore Previous Version" can bring it back.
    func save(_ manifest: MiniAppManifest, base: MiniAppManifest?) throws {
        let replaced = self.manifest(id: manifest.id)
        try executor.save(manifest, base: base)
        if let replaced, replaced != manifest {
            try? history.record(replaced)
            historyRevision += 1
        }
        miniAppsChanged()
    }

    /// Earlier versions of the mini-app, newest first.
    func history(of id: String) -> [MiniAppHistory.Entry] {
        _ = historyRevision
        return history.entries(id: id)
    }

    /// Saves the earlier version as the app's next version, so the one it replaces stays in the history.
    func restore(_ entry: MiniAppHistory.Entry) throws {
        guard let current = manifest(id: entry.manifest.id) else { return }
        try executor.save(MiniAppHistory.restoring(entry, over: current), base: current)
        try? history.swap(entry, for: current)
        historyRevision += 1
        miniAppsChanged()
    }

    /// Deletes the mini-app; its last version stays in the deleted apps, so it can be restored.
    func delete(id: String) async throws {
        if let manifest = manifest(id: id) {
            try deleted.record(manifest, source: executor.source(of: id))
        }
        do {
            try await executor.delete(id: id)
        } catch {
            if manifest(id: id) != nil { try? deleted.remove(id: id) }
            loadDeletedApps()
            throw error
        }
        try? history.delete(id: id)
        historyRevision += 1
        pins.remove(.miniApp(id))
        savePins()
        miniAppsChanged()
    }

    /// Brings a deleted app back under its id, as it was when it was deleted. A T3 Code app keeps going to
    /// T3 Code for edits. The entry stays when restoring fails.
    func restoreDeleted(_ entry: DeletedMiniApps.Entry) async throws {
        try await executor.restore(entry.manifest, source: entry.source)
        try? deleted.remove(id: entry.id)
        miniAppsChanged()
    }

    func forgetDeleted(_ entry: DeletedMiniApps.Entry) {
        try? deleted.remove(id: entry.id)
        loadDeletedApps()
    }

    /// Ids a new app must not take: installed apps and deleted ones that can still be restored.
    var reservedMiniAppIDs: Set<String> {
        Set(miniApps.map(\.id)).union(deleted.entries().map(\.id))
    }

    func loadDeletedApps() {
        let installed = Set(miniApps.map(\.id))
        deletedApps = deleted.entries().filter { !installed.contains($0.id) }
    }

    // MARK: Shortcuts

    /// Every app for the Apps grid: mini-apps and shortcuts, by name.
    var launcherApps: [LauncherApp] {
        LauncherApp.all(miniApps: miniApps, shortcuts: shortcuts)
    }

    /// The apps pinned to the dock or the sidebar that exist, in pin order.
    func pinnedApps(_ place: PinPlace) -> [LauncherApp] {
        pins.apps(place, miniApps: miniApps, shortcuts: shortcuts)
    }

    func shortcut(id: String) -> AppShortcut? {
        shortcuts.first { $0.id == id }
    }

    /// Adds or changes a shortcut; `pin` also pins it there (a full dock throws after saving).
    func saveShortcut(_ shortcut: AppShortcut, pin place: PinPlace? = nil) throws {
        try shortcutStore.save(shortcut)
        shortcuts = shortcutStore.all()
        loadAppIcons()
        if let place {
            try pin(.shortcut(shortcut.id), to: place)
        }
    }

    /// Fetches the App Store icons of catalog apps in the background; screenshots and demos show the symbols.
    private func loadAppIcons() {
        guard !demoMode else { return }
        AppIconCache.shared.load(shortcuts)
    }

    /// The App Store's apps for what the person typed or asked for; none in the demo, which stays offline.
    func searchAppIcons(_ query: String) async throws -> [AppStoreIcon.App] {
        guard !demoMode else { return [] }
        return try await AppIconCache.shared.search(query)
    }

    func deleteShortcut(id: String) throws {
        try shortcutStore.delete(id: id)
        shortcuts = shortcutStore.all()
        pins.remove(.shortcut(id))
        savePins()
    }

    // MARK: Pins

    func pin(_ ref: PinRef, to place: PinPlace) throws {
        try pins.pin(ref, to: place)
        savePins()
    }

    func unpin(_ ref: PinRef, from place: PinPlace) {
        pins.unpin(ref, from: place)
        savePins()
    }

    func movePins(in place: PinPlace, fromOffsets source: IndexSet, toOffset destination: Int) {
        pins.move(in: place, fromOffsets: source, toOffset: destination)
        savePins()
    }

    private func savePins() {
        guard !demoMode else { return }
        AppPinStore().save(pins)
    }

    private func miniAppsChanged() {
        miniApps = miniAppStore.all()
        loadDeletedApps()
        // Also when a sync removed one: its grants must not pass to a later mini-app with the same id.
        actions.prune(keeping: Set(miniApps.map(\.id)))
        WidgetCenter.shared.reloadAllTimelines()
        sendToWatch()
        Task { await readHealth() }
        // A T3 Code build whose checks lost track still finishes when its app arrives.
        Task { await builds.checkArrivals() }
    }

    /// The watch app renders the same mini-apps and shows the phone's values for keys it cannot read itself.
    private func sendToWatch() {
        watch.send(WatchPayload(miniApps: miniApps, snapshot: snapshot))
    }

    // MARK: Health

    /// Every key the stored mini-apps read.
    private var boundKeys: Set<String> {
        Set(miniApps.flatMap(\.dataBindings))
    }

    /// "Alle Health-Daten freigeben".
    func requestHealthAccess() async {
        await health.requestAccess(thenRead: boundKeys)
        health.observe(boundKeys)
        await steps.refresh()
    }

    /// "Medikamente & Sehhilfen freigeben".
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

    /// After a Health action: read the keys again. In demo mode nothing was saved, so today's total
    /// of the logged type goes up in the snapshot instead.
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

    // MARK: AI

    @ObservationIgnored private var prompt: MiniAppPrompt?

    func refreshAIStatus() {
        aiProvider = try? factory().resolve(aiSettings.provider).get()
    }

    func makeProvider(_ kind: AIProviderKind) throws -> any AIProvider {
        try factory().provider(kind, model: aiSettings.model(for: kind))
    }

    /// Apple Intelligence gets one repair round: each round is a full generation on the device. It writes layouts only.
    func makeGenerator() throws -> MiniAppGenerator {
        let kind = try factory().resolve(aiSettings.provider).get()
        let onDevice = kind == .appleIntelligence
        return MiniAppGenerator(provider: try makeProvider(kind), prompt: try loadPrompt(), maxRepairs: onDevice ? 1 : 2,
                                webApps: !onDevice, executorTools: executor.toolSearch(), renderProbe: WebRenderProbe())
    }

    /// The chat for the selected provider; demo mode answers from the demo values without a network. `fast`: the
    /// provider's fast model, for prompts typed on the home screen.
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

    /// The chat's `read_data`: reads what the keys need now (Health keys no mini-app shows yet included), then
    /// resolves them like a mini-app. Values stay on the device unless the chat sends them to the selected provider.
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

    /// Fetches the provider's models and caches them; demo mode answers with sample models.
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

    /// Called at every launch, also when HealthKit wakes the app in the background.
    func launched() {
        guard !demoMode else { return }
        steps.startObserving()
        Task { await readHealth() }
    }

    func becameActive() async {
        if demoMode {
            publish(DataSnapshot.steps(6_843, at: .now))
            // The Water example's ring.
            if snapshot.points["health.dietaryWater.today"] == nil {
                publish(["health.dietaryWater.today": DataPoint(.number(1_250), updatedAt: .now)])
            }
            await permissions.refresh()
            return
        }
        builds.becameActive()
        Task {
            await executor.syncIfStale()
            if executor.discovery.t3AccountID == nil { await executor.detect() }
            await executor.refreshTasks()
        }
        steps.startObserving()
        await steps.refresh()
        steps.startLiveUpdates()
        await readHealth()
        await permissions.refresh()
        await systemData.refresh()
        systemData.startLiveUpdates()
    }

    /// After a permission dialog: read the sources that became available.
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
    }

    /// `replacing`: keys a Health read covered; one it left out lost its value (deleted, access revoked). While the
    /// device is locked HealthKit fails every read, so nothing is removed then.
    private func publish(_ points: [String: DataPoint], replacing covered: Set<String> = []) {
        let removable = UIApplication.shared.isProtectedDataAvailable ? covered : []
        let changed = snapshot.replace(removable, with: points)
        snapshotChanged()
        // Not the step counter's read time: every read publishes again, and a page re-reads when told of a change.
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

/// The chat's data source on the app's model.
struct OrbitChatData: ChatDataSource {
    let model: OrbitModel

    func read(_ keys: [String]) async -> [DataReading] {
        await model.readChatData(keys).readings
    }

    func toolResult(_ readings: [DataReading]) async -> String {
        ChatData.toolResult(readings, context: DataContext(snapshot: await model.snapshot))
    }
}

/// Screenshots of "KI-Anbieter" with a model list: an Anthropic key and sample models kept in memory.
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
    /// Health or step values in the snapshot changed; open web apps get "orbit-data-changed".
    static let orbitHealthDataChanged = Notification.Name("OrbitHealthDataChanged")
}

/// A web app's Health reads: the same reader, keys and permission as layouts and the chat's `read_data`.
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
