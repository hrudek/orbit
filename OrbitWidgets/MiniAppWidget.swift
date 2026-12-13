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

    init(_ manifest: MiniAppManifest) {
        id = manifest.id
        name = manifest.name
        symbol = manifest.symbol
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
    }
}

struct MiniAppQuery: EntityQuery {
    func entities(for identifiers: [MiniAppEntity.ID]) async throws -> [MiniAppEntity] {
        MiniAppCatalog.load().filter { identifiers.contains($0.id) }.map(MiniAppEntity.init)
    }

    func suggestedEntities() async throws -> [MiniAppEntity] {
        MiniAppCatalog.withWidgets().map(MiniAppEntity.init)
    }

    func defaultResult() async -> MiniAppEntity? {
        MiniAppCatalog.withWidgets().first.map(MiniAppEntity.init)
    }
}

enum MiniAppCatalog {
    static func load() -> [MiniAppManifest] {
        MiniAppStore.shared.all()
    }

    static func withWidgets() -> [MiniAppManifest] {
        load().filter { !$0.widgets.families.isEmpty }
    }

    static func manifest(for configuration: SelectMiniAppIntent) -> MiniAppManifest? {
        let all = withWidgets()
        guard let id = configuration.miniApp?.id else { return all.first }
        return all.first { $0.id == id }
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
        MiniAppEntry(date: .now, manifest: MiniAppCatalog.withWidgets().first, snapshot: DataSnapshot())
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
    /// The watch face editor lists these; the watch app asks for new ones after each sync.
    func recommendations() -> [AppIntentRecommendation<SelectMiniAppIntent>] {
        MiniAppCatalog.withWidgets().map { manifest in
            var intent = SelectMiniAppIntent()
            intent.miniApp = MiniAppEntity(manifest)
            return AppIntentRecommendation(intent: intent, description: Text(manifest.name))
        }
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
