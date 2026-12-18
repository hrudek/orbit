import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct MiniAppWidget: Widget {
    static let kind = "MiniApp"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: SelectMiniAppIntent.self, provider: MiniAppProvider()) { entry in
            MiniAppWidgetView(entry: entry)
        }
        .configurationDisplayName("App")
        .description("Shows one of your apps.")
        .supportedFamilies(Self.families)
    }

    #if os(watchOS)
    static let families: [WidgetFamily] = [.accessoryCircular, .accessoryRectangular, .accessoryInline]
    #else
    static let families: [WidgetFamily] = [
        .systemSmall, .systemMedium, .systemLarge, .systemExtraLargePortrait,
        .accessoryCircular, .accessoryRectangular, .accessoryInline,
    ]
    #endif
}

struct SelectMiniAppIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Choose App" }
    static var description: IntentDescription { "Which app the widget shows." }

    @Parameter(title: "App")
    var miniApp: MiniAppEntity?

    #if os(iOS)
    /// Where the widget is on the Home Screen, for an app with a wallpaper background (Settings → Widgets →
    /// Transparent widgets in Orbit).
    @Parameter(title: "Position")
    var position: WallpaperSlotEntity?

    /// The calendars the widget's calendar data comes from; none picked shows every calendar.
    @Parameter(title: "Calendars")
    var calendars: [CalendarEntity]?
    #endif

    init() {}
}

struct MiniAppEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "App" }
    static var defaultQuery: MiniAppEntityQuery { MiniAppEntityQuery() }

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

struct MiniAppEntityQuery: EntityQuery {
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
    static let placeholderName = "Add an app in Orbit"
    #endif

    static func load() -> [MiniAppManifest] {
        MiniAppStore.shared.all()
    }

    static func manifest(for configuration: SelectMiniAppIntent) -> MiniAppManifest? {
        MiniAppPicker.manifest(id: configuration.miniApp?.id, in: load())
    }

    static func wallpaper(for configuration: SelectMiniAppIntent, manifest: MiniAppManifest?, family: WidgetFamily) -> WidgetWallpaperState {
        #if os(iOS)
        guard let family = MiniAppWidgetFamily(family) else { return .fallback }
        return WidgetWallpaperStore.shared.state(slot: configuration.position?.id, family: family, wallpaper: manifest?.widgets.wallpaper)
        #else
        .fallback
        #endif
    }
}

struct MiniAppEntry: TimelineEntry {
    let date: Date
    let manifest: MiniAppManifest?
    let snapshot: DataSnapshot
    var wallpaper: WidgetWallpaperState = .fallback
}

struct MiniAppProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MiniAppEntry {
        MiniAppEntry(date: .now, manifest: MiniAppPicker.defaultManifest(MiniAppCatalog.load()), snapshot: DataSnapshot())
    }

    func snapshot(for configuration: SelectMiniAppIntent, in context: Context) async -> MiniAppEntry {
        let now = Date.now
        let manifest = MiniAppCatalog.manifest(for: configuration)
        let stored = await WidgetData.snapshot(for: manifest, stored: SnapshotStore.shared.load(), at: now)
        var snapshot = await systemData(for: manifest, stored: stored, at: now, configuration: configuration)[0].1
        if context.isPreview, snapshot.points.isEmpty {
            snapshot.merge(DataSnapshot.steps(6_843, at: now))
        }
        return MiniAppEntry(date: now, manifest: manifest, snapshot: snapshot,
                            wallpaper: MiniAppCatalog.wallpaper(for: configuration, manifest: manifest, family: context.family))
    }

    func timeline(for configuration: SelectMiniAppIntent, in context: Context) async -> Timeline<MiniAppEntry> {
        let now = Date.now
        let manifest = MiniAppCatalog.manifest(for: configuration)
        let stored = await WidgetData.snapshot(for: manifest, stored: SnapshotStore.shared.load(), at: now)
        let midnight = WidgetClock.nextDay(after: now, calendar: .current)
        let sources = WidgetSystemData.sources(of: manifest)
        let wallpaper = MiniAppCatalog.wallpaper(for: configuration, manifest: manifest, family: context.family)
        let clock = manifest.map { WidgetClock.clock(of: $0.widgets) } ?? .none
        let clockDates = WidgetClock.dates(for: clock, after: now, before: midnight, calendar: .current) + [midnight]
        let entries = WidgetClock.entries(await systemData(for: manifest, stored: stored, at: now, configuration: configuration), adding: clockDates)
            .map { MiniAppEntry(date: $0.0, manifest: manifest, snapshot: $0.1, wallpaper: wallpaper) }
        let hourly = WidgetData.readsHealth(manifest) || !sources.isEmpty
        let nextHour = Calendar.current.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(60 * 60)
        let refresh = clock == .minute ? min(midnight, nextHour) : hourly ? min(midnight, now.addingTimeInterval(60 * 60)) : midnight
        #if os(iOS)
        OrbitLog(source: .widgets, category: "timeline").info("Timeline for \(manifest?.id ?? "no app") (\(context.family))")
        #endif
        return Timeline(entries: entries, policy: .after(refresh))
    }

    private func systemData(for manifest: MiniAppManifest?, stored: DataSnapshot, at now: Date,
                            configuration: SelectMiniAppIntent) async -> [(Date, DataSnapshot)] {
        #if os(iOS)
        await WidgetSystemData.entries(for: manifest, stored: stored, at: now,
                                       calendars: CalendarSelection(configuration.calendars?.map(\.id)))
        #else
        await WidgetSystemData.entries(for: manifest, stored: stored, at: now)
        #endif
    }

    #if os(watchOS)
    // Since watchOS 26 only an empty list makes a complication configurable; with recommendations, picking a
    // mini-app on the watch does nothing.
    func recommendations() -> [AppIntentRecommendation<SelectMiniAppIntent>] {
        []
    }
    #endif
}

struct MiniAppWidgetView: View {
    let entry: MiniAppEntry
    @Environment(\.widgetFamily) private var widgetFamily
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if let manifest = entry.manifest, let family = MiniAppWidgetFamily(widgetFamily) {
            if entry.wallpaper == .calibrating, renderingMode == .fullColor, let marker = WallpaperMarker.color(for: family) {
                Image(systemName: "viewfinder")
                    .font(.title)
                    .foregroundStyle(.white)
                    .accessibilityLabel("Calibrating the transparent background")
                    .containerBackground(Color(red: Double(marker.red) / 255, green: Double(marker.green) / 255,
                                               blue: Double(marker.blue) / 255), for: .widget)
            } else {
                let context = DataContext(snapshot: entry.snapshot, date: entry.date)
                MiniAppWidgetContent(manifest: manifest, family: family, context: context)
                    .modifier(WidgetTap(manifest: manifest, family: family, context: context))
                    .modifier(ContentBackdrop(manifest: manifest, family: family, wallpaper: entry.wallpaper))
                    .containerBackground(for: .widget) {
                        WidgetBackdrop(manifest: manifest, family: family, wallpaper: entry.wallpaper)
                    }
            }
        } else {
            MissingMiniApp(family: widgetFamily)
                .containerBackground(.fill.tertiary, for: .widget)
        }
    }
}

/// The wallpaper crop behind the widget in the full-color Home Screen style; otherwise the fill or default
/// background, which the tinted and clear styles replace with the system's glass.
private struct WidgetBackdrop: View {
    let manifest: MiniAppManifest
    let family: MiniAppWidgetFamily
    let wallpaper: WidgetWallpaperState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor, case .crop(let light, let dark) = wallpaper,
           let image = UIImage(data: colorScheme == .dark ? dark ?? light : light) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .overlay(Color.black.opacity(manifest.widgets.wallpaper?.dim ?? 0))
        } else {
            MiniAppWidgetBackground(tint: manifest.tintColor, fill: family.isAccessory ? nil : manifest.widgets.background)
        }
    }
}

/// iOS draws the full-color container background lighter than the same color in the content, so the fill or
/// default background is laid again behind the content, out over the content margins to the widget's edges.
private struct ContentBackdrop: ViewModifier {
    let manifest: MiniAppManifest
    let family: MiniAppWidgetFamily
    let wallpaper: WidgetWallpaperState
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetContentMargins) private var margins

    func body(content: Content) -> some View {
        if showsBackground, renderingMode == .fullColor, !family.isAccessory, wallpaper == .fallback {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    MiniAppWidgetBackground(tint: manifest.tintColor, fill: manifest.widgets.background)
                        .padding(EdgeInsets(top: -margins.top, leading: -margins.leading,
                                            bottom: -margins.bottom, trailing: -margins.trailing))
                }
        } else {
            content
        }
    }
}

private struct MissingMiniApp: View {
    let family: WidgetFamily

    var body: some View {
        if family == .accessoryCircular {
            Image(systemName: "circle.hexagongrid")
                .font(.title3)
                .accessibilityLabel("App not found")
        } else {
            Label("App not found – open Orbit to sync", systemImage: "circle.hexagongrid")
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
        case .systemExtraLargePortrait: self = .systemExtraLargePortrait
        #endif
        case .accessoryCircular: self = .accessoryCircular
        case .accessoryRectangular: self = .accessoryRectangular
        case .accessoryInline: self = .accessoryInline
        default: return nil
        }
    }
}
