import Combine
import SwiftUI

struct StepsView: View {
    let counter: StepCounter
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = Date.now

    var body: some View {
        let steps = counter.snapshot.steps(on: today)
        ScrollView {
            VStack(spacing: 10) {
                StepRing(steps: steps)
                    .frame(width: 120, height: 120)
                Text("Ziel \(StepSnapshot.goal.formatted())")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if !counter.isAvailable {
                    Text("Health ist auf diesem Gerät nicht verfügbar.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                } else if counter.needsAuthorization {
                    Button("Health-Zugriff erlauben") {
                        Task { await counter.requestAuthorization() }
                    }
                    .tint(.green)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Schritte")
        .task { await counter.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                today = .now
                Task { await counter.refresh() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            today = .now
            Task { await counter.refresh() }
        }
    }
}

private struct StepRing: View {
    let steps: Int

    var body: some View {
        ZStack {
            Circle()
                .stroke(.green.opacity(0.25), lineWidth: 12)
            Circle()
                .trim(from: 0, to: StepSnapshot.progress(steps))
                .stroke(.green, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut, value: steps)
            VStack(spacing: 0) {
                Text(steps, format: .number)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("Schritte")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
        }
    }
}
