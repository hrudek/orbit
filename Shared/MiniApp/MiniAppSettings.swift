import Foundation

/// What the user set for one app in its own screen in Orbit; the app and its widgets follow it.
public struct MiniAppSettings: Codable, Hashable, Sendable {
    /// By `calendarIdentifier`; none shows every calendar.
    public var calendarIDs: [String]?

    public init(calendarIDs: [String]? = nil) {
        self.calendarIDs = calendarIDs
    }

    public var calendars: CalendarSelection? { CalendarSelection(calendarIDs) }
}

public struct MiniAppSettingsStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var shared: MiniAppSettingsStore {
        MiniAppSettingsStore(url: OrbitShared.containerURL.appending(path: "miniapp-settings.json", directoryHint: .notDirectory))
    }

    public func all() -> [String: MiniAppSettings] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: MiniAppSettings].self, from: data)) ?? [:]
    }

    public func load(_ appID: String) -> MiniAppSettings {
        all()[appID] ?? MiniAppSettings()
    }

    public func save(_ settings: MiniAppSettings, for appID: String) throws {
        var all = all()
        all[appID] = settings == MiniAppSettings() ? nil : settings
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(all).write(to: url, options: .atomic)
    }
}

extension MiniAppManifest {
    /// The system data the app's keys and queries read.
    public var systemSources: Set<SystemDataKey.Source> {
        var sources = Set(dataBindings.compactMap(SystemDataKey.Source.of(key:)))
        if !parsedQueries.isEmpty { sources.insert(.queries) }
        return sources
    }

    public var readsCalendar: Bool {
        !systemSources.isDisjoint(with: SystemDataKey.Source.calendarEvents) || queryPermissions.contains(.calendar)
    }

    public var hasSettings: Bool { readsCalendar }
}
