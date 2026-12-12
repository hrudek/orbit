import SwiftUI
import WidgetKit

struct ComplicationEntry: TimelineEntry {
    let date: Date
}

struct ComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry {
        ComplicationEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        completion(ComplicationEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        completion(Timeline(entries: [ComplicationEntry(date: .now)], policy: .never))
    }
}

struct OrbitComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitComplication", provider: ComplicationProvider()) { _ in
            Image(systemName: "circle.hexagongrid")
                .widgetAccentable()
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Orbit")
        .description("Platzhalter-Komplikation.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

@main
struct OrbitWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        OrbitComplication()
    }
}
