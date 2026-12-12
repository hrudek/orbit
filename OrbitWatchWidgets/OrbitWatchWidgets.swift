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

/// Queries HealthKit (access is granted in the Watch app) and falls back to the App Group cache
/// when HealthKit refuses, e.g. before access was granted or while the watch is locked.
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
        let reply = TimelineReply(send: completion)
        Task {
            let now = Date.now
            let steps = await todaysSteps(now: now)
            let calendar = Calendar.current
            let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
            let entries = [
                StepEntry(date: now, steps: steps),
                StepEntry(date: midnight, steps: 0),
            ]
            reply.send(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
        }
    }

    private func todaysSteps(now: Date) async -> Int {
        guard let steps = await StepReader().todaysSteps() else {
            return StepSnapshot.load().steps(on: now)
        }
        StepSnapshot(steps: steps, date: now).save()
        return steps
    }
}

/// WidgetKit's completion handler is not Sendable; WidgetKit accepts the call from any thread.
private struct TimelineReply: @unchecked Sendable {
    let send: (Timeline<StepEntry>) -> Void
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
