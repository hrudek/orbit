import SwiftUI
import WidgetKit

struct StepEntry: TimelineEntry {
    let date: Date
    let steps: Int

    var progress: Double {
        StepSnapshot.progress(steps)
    }

    var relevance: TimelineEntryRelevance? {
        TimelineEntryRelevance(score: steps >= StepSnapshot.goal ? 0.1 : Float(1 - progress * 0.7))
    }
}

/// Reads the step count the Watch app caches in the App Group; this extension has no HealthKit access.
/// The app reloads the timelines when the count changes; the hourly policy only covers missed reloads.
struct StepProvider: TimelineProvider {
    func placeholder(in context: Context) -> StepEntry {
        StepEntry(date: .now, steps: 6_400)
    }

    func getSnapshot(in context: Context, completion: @escaping (StepEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(StepEntry(date: .now, steps: StepSnapshot.load().steps(on: .now)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StepEntry>) -> Void) {
        let now = Date.now
        let cached = StepSnapshot.load()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let entries = [
            StepEntry(date: now, steps: cached.steps(on: now)),
            StepEntry(date: midnight, steps: 0),
        ]
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(60 * 60))))
    }
}

struct StepComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StepEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.progress) {
                Image(systemName: "figure.walk")
            } currentValueLabel: {
                Text(Self.compact(entry.steps))
            }
            .gaugeStyle(.accessoryCircular)
            .tint(.green)
        case .accessoryCorner:
            Image(systemName: "figure.walk")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    Gauge(value: entry.progress) {
                        Text("Schritte")
                    } currentValueLabel: {
                        Text(Self.compact(entry.steps))
                    }
                    .tint(.green)
                }
        case .accessoryInline:
            Label("\(entry.steps.formatted()) Schritte", systemImage: "figure.walk")
        default:
            VStack(alignment: .leading, spacing: 2) {
                Label("Schritte", systemImage: "figure.walk")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .widgetAccentable()
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(entry.steps, format: .number)
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                    Text("/ \(StepSnapshot.goal.formatted())")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: entry.progress)
                    .tint(.green)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func compact(_ steps: Int) -> String {
        guard steps >= 1_000 else { return steps.formatted() }
        let thousands = Double(steps) / 1_000
        return thousands.formatted(.number.precision(.fractionLength(steps < 10_000 ? 1 : 0))) + "k"
    }
}

struct StepComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: StepSnapshot.widgetKind, provider: StepProvider()) { entry in
            StepComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Schritte")
        .description("Heutige Schritte und Fortschritt zum Tagesziel.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

@main
struct OrbitWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        StepComplication()
    }
}
