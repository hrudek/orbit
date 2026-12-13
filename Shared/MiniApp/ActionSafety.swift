import Foundation

/// The owner's per-mini-app grants. A grant covers the actions of one category that the mini-app
/// used when the owner allowed it: a new version that adds an action in that category asks again.
/// The app only; widgets and the watch never run actions.
public final class ActionGrantStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "miniApp.actionGrants") {
        self.defaults = defaults
        self.key = key
    }

    /// Mini-app id → granted action ids.
    private var all: [String: Set<String>] {
        get {
            (defaults.data(forKey: key)).flatMap { try? JSONDecoder().decode([String: Set<String>].self, from: $0) } ?? [:]
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue.filter { !$0.value.isEmpty }), forKey: key)
        }
    }

    public func isGranted(_ action: ActionSpec, for appID: String) -> Bool {
        !action.needsGrant || all[appID]?.contains(action.id) == true
    }

    public func grant(_ actions: [ActionSpec], for appID: String) {
        var grants = all
        grants[appID, default: []].formUnion(actions.filter(\.needsGrant).map(\.id))
        all = grants
    }

    /// Categories the mini-app holds a grant for, in catalog order.
    public func categories(for appID: String) -> [ActionCategory] {
        let ids = all[appID] ?? []
        let categories = Set(ids.compactMap { ActionCatalog.spec($0)?.category })
        return ActionCategory.allCases.filter(categories.contains)
    }

    public func grantedActions(for appID: String) -> [ActionSpec] {
        (all[appID] ?? []).compactMap(ActionCatalog.spec).sorted { $0.id < $1.id }
    }

    public func revoke(_ category: ActionCategory, for appID: String) {
        var grants = all
        grants[appID] = grants[appID]?.filter { ActionCatalog.spec($0)?.category != category }
        all = grants
    }

    public func revokeAll(for appID: String) {
        var grants = all
        grants[appID] = nil
        all = grants
    }

    /// Mini-app ids with at least one grant.
    public var appIDs: [String] {
        all.keys.sorted()
    }
}

/// What has to happen before a list of actions runs.
public struct ActionPlan: Sendable {
    public var specs: [ActionSpec]

    public init(_ specs: [ActionSpec]) {
        self.specs = specs
    }

    /// Categories the owner still has to allow, with every action of `manifest` in them, so one
    /// sheet covers what the mini-app can do there.
    public func missingGrants(for manifest: MiniAppManifest, in store: ActionGrantStore) -> [ActionCategory: [ActionSpec]] {
        let missing = Set(specs.filter { !store.isGranted($0, for: manifest.id) }.map(\.category))
        guard !missing.isEmpty else { return [:] }
        let used = manifest.actionIDs.compactMap(ActionCatalog.spec)
        return Dictionary(grouping: used.filter { missing.contains($0.category) && $0.needsGrant }, by: \.category)
    }

    /// Destructive actions always ask, every time.
    public var needsConfirmation: Bool {
        specs.contains(where: \.destructive)
    }

    public func confirmationMessage(appName: String) -> String {
        let titles = specs.filter(\.destructive).map(\.title)
        return "\(appName) wants to: \(titles.joined(separator: ", ")). This can't be undone."
    }
}

/// At most `perApp` actions a minute per mini-app and `perAction` of the same action.
public struct ActionRateLimiter: Sendable {
    public var perApp: Int
    public var perAction: Int
    public var window: TimeInterval
    private var history: [String: [Date]] = [:]

    public init(perApp: Int = ActionCatalog.perMiniAppPerMinute, perAction: Int = ActionCatalog.perActionPerMinute, window: TimeInterval = 60) {
        self.perApp = perApp
        self.perAction = perAction
        self.window = window
    }

    /// Records the actions and returns true when all of them fit; records nothing otherwise.
    public mutating func allow(_ actions: [String], app: String, now: Date = .now) -> Bool {
        let since = now.addingTimeInterval(-window)
        func recent(_ key: String) -> Int {
            history[key]?.filter { $0 > since }.count ?? 0
        }
        guard recent(app) + actions.count <= perApp else { return false }
        for (action, count) in Dictionary(grouping: actions, by: { $0 }).mapValues(\.count) {
            guard recent("\(app)|\(action)") + count <= perAction else { return false }
        }
        for key in [app] + actions.map({ "\(app)|\($0)" }) {
            history[key] = (history[key] ?? []).filter { $0 > since }
        }
        history[app]! += Array(repeating: now, count: actions.count)
        for action in actions {
            history["\(app)|\(action)"]!.append(now)
        }
        return true
    }
}

/// What actions created, so "undo last" and "delete last" only ever touch the same mini-app's entries.
public struct ActionJournalEntry: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case health, event, reminder
    }

    public var id: UUID
    public var appID: String
    public var action: String
    public var kind: Kind
    /// Health: sample UUIDs; EventKit: the item identifier.
    public var identifiers: [String]
    /// Health: the sample type of each identifier.
    public var types: [String]
    public var date: Date

    public init(id: UUID = UUID(), appID: String, action: String, kind: Kind, identifiers: [String], types: [String] = [], date: Date = .now) {
        self.id = id
        self.appID = appID
        self.action = action
        self.kind = kind
        self.identifiers = identifiers
        self.types = types
        self.date = date
    }
}

public final class ActionJournal: @unchecked Sendable {
    public static let shared = ActionJournal(url: OrbitShared.containerURL.appending(path: "ActionJournal.json"))
    public static let maxEntries = 500

    public let url: URL
    private let lock = NSLock()

    public init(url: URL) {
        self.url = url
    }

    public func entries() -> [ActionJournalEntry] {
        lock.withLock { read() }
    }

    private func read() -> [ActionJournalEntry] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([ActionJournalEntry].self, from: $0) } ?? []
    }

    private func write(_ entries: [ActionJournalEntry]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }

    public func append(_ entry: ActionJournalEntry) {
        lock.withLock { write(Array((read() + [entry]).suffix(Self.maxEntries))) }
    }

    public func last(app: String, kind: ActionJournalEntry.Kind) -> ActionJournalEntry? {
        entries().last { $0.appID == app && $0.kind == kind }
    }

    public func remove(_ id: UUID) {
        lock.withLock { write(read().filter { $0.id != id }) }
    }

    public func removeAll(app: String) {
        lock.withLock { write(read().filter { $0.appID != app }) }
    }
}

extension MiniAppManifest {
    /// Every action id the layout's components run, in order, without duplicates.
    public var actionIDs: [String] {
        var seen = Set<String>()
        return layout.allNodes.flatMap(\.invocations).map(\.action).filter { seen.insert($0).inserted }
    }

    /// Whether the mini-app writes anything or has state: then it is more than a view.
    public var isInteractive: Bool {
        layout.allNodes.contains { $0.content.isInteractive }
    }
}
