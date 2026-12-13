import AppIntents
import SwiftUI
import WidgetKit

/// The one widget kind on iPhone and Apple Watch: shows the mini-app picked in its configuration.
struct MiniAppWidget: Widget {
    static let kind = "MiniApp"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: SelectMiniAppIntent.self, provider: MiniAppProvider()) { entry in
            MiniAppWidgetView(entry: entry)
        }
        .configurationDisplayName("Mini-App")
        .description("Shows one of your mini-apps.")
        .supportedFamilies(Self.families)
    }

    #if os(watchOS)
    static let families: [WidgetFamily] = [.accessoryCircular, .accessoryRectangular, .accessoryInline]
    #else
    static let families: [WidgetFamily] = [
        .systemSmall, .systemMedium, .systemLarge,
        .accessoryCircular, .accessoryRectangular, .accessoryInline,
    ]
    #endif
}

// MARK: - Configuration

struct SelectMiniAppIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Choose Mini-App" }
    static var description: IntentDescription { "Which mini-app the widget shows." }

    @Parameter(title: "Mini-App")
    var miniApp: MiniAppEntity?

    init() {}
}

struct MiniAppEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Mini-App" }
    static var defaultQuery: MiniAppQuery { MiniAppQuery() }

    let id: String
    let name: String
    let symbol: String

    init(_ option: MiniAppPicker.Option) {
        id = option.id
        name = option.name
        symbol = option.symbol
    }

    init(_ manifest: MiniAppManifest) {
        self.init(MiniAppPicker.Option(manifest))
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
    }
}

/// Runs in the widget extension (on the watch: the complication's) when the person edits the widget. It only
/// reads the App Group store, never throws and never returns an empty list: before the first sync it offers
/// one entry that says what to do.
struct MiniAppQuery: EntityQuery {
    func entities(for identifiers: [MiniAppEntity.ID]) async throws -> [MiniAppEntity] {
        MiniAppPicker.options(for: identifiers, in: MiniAppCatalog.load(), placeholderName: MiniAppCatalog.placeholderName)
            .map(MiniAppEntity.init)
    }

    func suggestedEntities() async throws -> [MiniAppEntity] {
        let options = MiniAppPicker.options(MiniAppCatalog.load(), placeholderName: MiniAppCatalog.placeholderName)
        #if os(iOS)
        OrbitLog(source: .widgets, category: "configuration").info("Picker offers \(options.map(\.id))")
        #endif
        return options.map(MiniAppEntity.init)
    }

    func defaultResult() async -> MiniAppEntity? {
        MiniAppEntity(MiniAppPicker.defaultOption(MiniAppCatalog.load(), placeholderName: MiniAppCatalog.placeholderName))
    }
}

enum MiniAppCatalog {
    #if os(watchOS)
    static let placeholderName = "Open Orbit on iPhone to sync"
    #else
    static let placeholderName = "Add a mini-app in Orbit"
    #endif

    static func load() -> [MiniAppManifest] {
        MiniAppStore.shared.all()
    }

    static func manifest(for configuration: SelectMiniAppIntent) -> MiniAppManifest? {
        MiniAppPicker.manifest(id: configuration.miniApp?.id, in: load())
    }
}

// MARK: - Timeline

struct MiniAppEntry: TimelineEntry {
    let date: Date
    let manifest: MiniAppManifest?
    let snapshot: DataSnapshot
}

struct MiniAppProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MiniAppEntry {
        MiniAppEntry(date: .now, manifest: MiniAppPicker.defaultManifest(MiniAppCatalog.load()), snapshot: DataSnapshot())
    }

    func snapshot(for configuration: SelectMiniAppIntent, in context: Context) async -> MiniAppEntry {
        let now = Date.now
        let manifest = MiniAppCatalog.manifest(for: configuration)
        let stored = await WidgetData.snapshot(for: manifest, stored: SnapshotStore.shared.load(), at: now)
        var snapshot = await WidgetSystemData.entries(for: WidgetSystemData.sources(of: manifest), stored: stored, at: now)[0].1
        if context.isPreview, snapshot.points.isEmpty {
            snapshot.merge(DataSnapshot.steps(6_843, at: now))
        }
        return MiniAppEntry(date: now, manifest: manifest, snapshot: snapshot)
    }

    func timeline(for configuration: SelectMiniAppIntent, in context: Context) async -> Timeline<MiniAppEntry> {
        let now = Date.now
        let manifest = MiniAppCatalog.manifest(for: configuration)
        let stored = await WidgetData.snapshot(for: manifest, stored: SnapshotStore.shared.load(), at: now)
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        let sources = WidgetSystemData.sources(of: manifest)
        var entries = await WidgetSystemData.entries(for: sources, stored: stored, at: now)
            .map { MiniAppEntry(date: $0.0, manifest: manifest, snapshot: $0.1) }
        if let last = entries.last, last.date < midnight {
            entries.append(MiniAppEntry(date: midnight, manifest: manifest, snapshot: last.snapshot))
        }
        let hourly = WidgetData.readsHealth(manifest) || !sources.isEmpty
        let refresh = hourly ? min(midnight, now.addingTimeInterval(60 * 60)) : midnight
        #if os(iOS)
        OrbitLog(source: .widgets, category: "timeline").info("Timeline for \(manifest?.id ?? "no mini-app") (\(context.family))")
        #endif
        return Timeline(entries: entries, policy: .after(refresh))
    }

    #if os(watchOS)
    /// None on purpose. Since watchOS 26 an empty list is what makes a complication configurable: the face
    /// editor and the Smart Stack then offer the mini-app picker (`MiniAppQuery`). With recommendations the
    /// widget counts as preconfigured, and tapping its mini-app option on the watch loaded and did nothing.
    func recommendations() -> [AppIntentRecommendation<SelectMiniAppIntent>] {
        []
    }
    #endif
}

// MARK: - View

struct MiniAppWidgetView: View {
    let entry: MiniAppEntry
    @Environment(\.widgetFamily) private var widgetFamily

    var body: some View {
        if let manifest = entry.manifest, let family = MiniAppWidgetFamily(widgetFamily) {
            MiniAppWidgetContent(manifest: manifest, family: family, context: DataContext(snapshot: entry.snapshot, date: entry.date))
                .widgetURL(OrbitShared.miniAppURL(id: manifest.id))
                .containerBackground(for: .widget) {
                    MiniAppWidgetBackground(tint: manifest.tintColor)
                }
        } else {
            MissingMiniApp(family: widgetFamily)
                .containerBackground(.fill.tertiary, for: .widget)
        }
    }
}

/// The configured mini-app is gone from this device, or nothing has synced yet.
private struct MissingMiniApp: View {
    let family: WidgetFamily

    var body: some View {
        if family == .accessoryCircular {
            Image(systemName: "circle.hexagongrid")
                .font(.title3)
                .accessibilityLabel("Mini-app not found")
        } else {
            Label("Mini-app not found – open Orbit to sync", systemImage: "circle.hexagongrid")
                .font(.caption)
        }
    }
}

extension MiniAppWidgetFamily {
    init?(_ family: WidgetFamily) {
        switch family {
        #if !os(watchOS)
        case .systemSmall: self = .systemSmall
        case .systemMedium: self = .systemMedium
        case .systemLarge: self = .systemLarge
        #endif
        case .accessoryCircular: self = .accessoryCircular
        case .accessoryRectangular: self = .accessoryRectangular
        case .accessoryInline: self = .accessoryInline
        default: return nil
        }
    }
}
