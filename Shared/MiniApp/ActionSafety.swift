import Foundation

public struct ActionGrant: Hashable, Sendable, Identifiable {
    public var spec: ActionSpec
    public var target: String?

    public init(spec: ActionSpec, target: String? = nil) {
        self.spec = spec
        self.target = target
    }

    public init?(key: String) {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard let spec = parts.first.flatMap(ActionCatalog.spec) else { return nil }
        self.init(spec: spec, target: parts.count == 2 ? parts[1] : nil)
    }

    public init(spec: ActionSpec, params: [String: ActionValue]) {
        switch spec.id {
        case "system.runShortcut": self.init(spec: spec, target: params["name"]?.text ?? "")
        case "system.openURL": self.init(spec: spec, target: Self.linkTarget(params["url"]?.text))
        default: self.init(spec: spec)
        }
    }

    public static func isTargeted(_ spec: ActionSpec) -> Bool {
        spec.id == "system.runShortcut" || spec.id == "system.openURL"
    }

    public static func linkTarget(_ text: String?) -> String {
        guard let text, let url = URL(string: text), let scheme = url.scheme else { return "" }
        if let host = url.host(), !host.isEmpty { return "\(scheme)://\(host.lowercased())" }
        return "\(scheme):"
    }

    public var key: String {
        target.map { "\(spec.id)|\($0)" } ?? spec.id
    }

    public var id: String { key }

    public var text: String {
        switch (spec.id, target) {
        case ("system.runShortcut", let name?): "run the Shortcut “\(name)”"
        case ("system.openURL", let link?): "open \(link) links"
        default: spec.grantText
        }
    }
}

public final class ActionGrantStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "miniApp.actionGrants") {
        self.defaults = defaults
        self.key = key
    }

    private var all: [String: Set<String>] {
        get {
            (defaults.data(forKey: key)).flatMap { try? JSONDecoder().decode([String: Set<String>].self, from: $0) } ?? [:]
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue.filter { !$0.value.isEmpty }), forKey: key)
        }
    }

    public func isGranted(_ grant: ActionGrant, for appID: String) -> Bool {
        !grant.spec.needsGrant || all[appID]?.contains(grant.key) == true
    }

    public func grant(_ grants: [ActionGrant], for appID: String) {
        var stored = all
        stored[appID, default: []].formUnion(grants.filter(\.spec.needsGrant).map(\.key))
        all = stored
    }

    public func categories(for appID: String) -> [ActionCategory] {
        let categories = Set(grants(for: appID).map(\.spec.category))
        return ActionCategory.allCases.filter(categories.contains)
    }

    public func grants(for appID: String) -> [ActionGrant] {
        (all[appID] ?? []).compactMap(ActionGrant.init(key:)).sorted { $0.key < $1.key }
    }

    public func revoke(_ category: ActionCategory, for appID: String) {
        var stored = all
        stored[appID] = stored[appID]?.filter { ActionGrant(key: $0)?.spec.category != category }
        all = stored
    }

    public func revokeAll(for appID: String) {
        var stored = all
        stored[appID] = nil
        all = stored
    }

    public var appIDs: [String] {
        all.keys.sorted()
    }
}

public struct ActionStep: Sendable {
    public var spec: ActionSpec
    public var params: [String: ActionValue]
    public var invocation: MiniAppInvocation

    public init(spec: ActionSpec, params: [String: ActionValue], invocation: MiniAppInvocation) {
        self.spec = spec
        self.params = params
        self.invocation = invocation
    }

    public var grant: ActionGrant {
        ActionGrant(spec: spec, params: params)
    }

    public var passesInputToShortcut: Bool {
        guard spec.id == "system.runShortcut" else { return false }
        switch invocation.params["input"] {
        case .input?, .data?: return true
        default: return false
        }
    }
}

public struct ActionPlan: Sendable {
    public var steps: [ActionStep]

    public init(_ steps: [ActionStep]) {
        self.steps = steps
    }

    public var specs: [ActionSpec] {
        steps.map(\.spec)
    }

    public func missingGrants(for manifest: MiniAppManifest, in store: ActionGrantStore) -> [ActionCategory: [ActionGrant]] {
        let missing = steps.map(\.grant).filter { !store.isGranted($0, for: manifest.id) }
        guard !missing.isEmpty else { return [:] }
        let categories = Set(missing.map(\.spec.category))
        var grants = manifest.actionIDs.compactMap(ActionCatalog.spec)
            .filter { categories.contains($0.category) && $0.needsGrant && !ActionGrant.isTargeted($0) }
            .map { ActionGrant(spec: $0) }
        for grant in missing where !grants.contains(grant) { grants.append(grant) }
        return Dictionary(grouping: grants, by: \.spec.category)
    }

    public var needsConfirmation: Bool {
        steps.contains { $0.spec.destructive || $0.passesInputToShortcut }
    }

    public var confirmationTitle: String {
        steps.filter { $0.spec.destructive || $0.passesInputToShortcut }.map(\.spec.title).joined(separator: ", ")
    }

    public func confirmationMessage(appName: String) -> String {
        var parts: [String] = []
        let destructive = steps.filter(\.spec.destructive).map(\.spec.title)
        if !destructive.isEmpty { parts.append("\(appName) wants to: \(destructive.joined(separator: ", ")). This can't be undone.") }
        for step in steps where step.passesInputToShortcut {
            let name = step.params["name"]?.text ?? ""
            let input = step.params["input"]?.text.map { "“\($0)”" } ?? "no text"
            parts.append("\(appName) wants to run the Shortcut “\(name)” with \(input).")
        }
        return parts.joined(separator: "\n")
    }
}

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

public struct ActionJournalEntry: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case health, event, reminder
    }

    public var id: UUID
    public var appID: String
    public var action: String
    public var kind: Kind
    public var identifiers: [String]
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
    public var actionIDs: [String] {
        var seen = Set<String>()
        let ids = layout.allNodes.flatMap(\.invocations).map(\.action) + (web?.actions ?? [])
        return ids.filter { seen.insert($0).inserted }
    }

    public var isInteractive: Bool {
        layout.allNodes.contains { $0.content.isInteractive } || web?.actions.isEmpty == false
    }
}
