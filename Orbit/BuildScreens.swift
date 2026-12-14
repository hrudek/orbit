import SwiftUI

/// The small pill on home while builds run in the background: "Building Sleep … 2/4", "Sleep is ready",
/// "Build failed". Tapping it opens the finished app, the failure or the running build; with several, the Builds list.
struct BuildPill: View {
    let queue: BuildQueue
    let open: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        if let build = featured {
            Button(action: open) {
                OrbitIsland(text: text(for: build), badge: queue.background.count > 1 ? "+\(queue.background.count - 1)" : nil) {
                    icon(for: build)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows your app builds")
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// A running build first, then a failed one, then a finished one.
    private var featured: MiniAppBuild? {
        let builds = queue.background
        return builds.first { $0.state.isActive } ?? builds.first { $0.failure != nil } ?? builds.first
    }

    @ViewBuilder private func icon(for build: MiniAppBuild) -> some View {
        switch build.state {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.ok)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        default: ProgressView().controlSize(.small)
        }
    }

    private func text(for build: MiniAppBuild) -> String {
        switch build.state {
        case .done: "\(build.title) is ready"
        case .failed: "Building \(build.title) failed"
        case .queued: "Waiting: \(build.title)"
        default: "Building \(build.title) … \(build.state.stepNumber ?? 1)/\(BuildState.steps.count)"
        }
    }
}

/// The island at the top of home: one short line in a capsule, for running builds and for instant results such as
/// "Shortcut created".
struct OrbitIsland<Icon: View>: View {
    let text: String
    var badge: String?
    @ViewBuilder let icon: Icon
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            icon
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(theme.primary)
                .lineLimit(1)
            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .orbitSurface(.field, in: Capsule())
    }
}

/// A command from the prompt field that finished at once: a checkmark and one line instead of the chat. It goes
/// away by itself; a tap opens the chat with the exchange.
struct InstantResult: Identifiable {
    let id = UUID()
    let session: ChatSession
    let text: String
}

struct InstantPill: View {
    let result: InstantResult
    let open: () -> Void
    let dismiss: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Button(action: open) {
            OrbitIsland(text: result.text) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.ok)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the chat")
        .transition(.move(edge: .top).combined(with: .opacity))
        .sensoryFeedback(.success, trigger: result.id)
        .task(id: result.id) {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { dismiss() }
        }
    }
}

/// Every background build with its steps: reopen or cancel a running one, open a finished mini-app, retry a failed one.
/// A reopened build's sheet opens on top of the list.
struct BuildsSheet<Builder: View>: View {
    let queue: BuildQueue
    /// The sheet for a running build, watching it again.
    let makeComposer: (MiniAppBuild) -> MiniAppComposer
    @Binding var composer: MiniAppComposer?
    let openMiniApp: (String) -> Void
    let openDataAccess: () -> Void
    @ViewBuilder let builder: (MiniAppComposer) -> Builder
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        NavigationStack {
            List {
                if queue.background.isEmpty {
                    ContentUnavailableView("No builds", systemImage: "hammer",
                                           description: Text("Builds you continue in the background show up here."))
                }
                ForEach(queue.background) { build in
                    BuildRow(build: build, queue: queue, reopen: { composer = makeComposer($0) }, openMiniApp: openMiniApp,
                             openDataAccess: openDataAccess)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Builds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(item: $composer) { builder($0) }
        .presentationBackground {
            if theme.isGlass {
                Rectangle().fill(.regularMaterial).overlay(theme.windowFill)
            } else {
                theme.windowFill
            }
        }
    }
}

private struct BuildRow: View {
    let build: MiniAppBuild
    let queue: BuildQueue
    let reopen: (MiniAppBuild) -> Void
    let openMiniApp: (String) -> Void
    let openDataAccess: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(build.title)
                        .font(.headline)
                        .foregroundStyle(theme.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(build.state == .done ? "Ready" : build.failure != nil ? "Failed" : build.state.title)
                    .font(.caption)
                    .foregroundStyle(theme.secondary)
            }
            if build.state != .done, build.failure == nil {
                steps
            }
            if let failure = build.failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if build.state == .done, !build.missingAccess.isEmpty {
                Button("Allow \(build.missingAccess.map(\.title).joined(separator: ", "))", systemImage: "hand.raised.fill",
                       action: openDataAccess)
                    .font(.footnote)
            }
            actions
                .font(.footnote)
                .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.clear)
        .swipeActions {
            if !build.state.isActive {
                Button("Remove", role: .destructive) { queue.dismiss(build) }
            }
        }
    }

    private var subtitle: String {
        let time = (build.finishedAt ?? build.startedAt).formatted(date: .omitted, time: .shortened)
        return "\(time) · \(MiniAppBuild.shortTitle(build.request.instruction))"
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(BuildState.steps.enumerated()), id: \.offset) { index, step in
                let current = (build.state.stepNumber ?? 0) - 1
                HStack(spacing: 8) {
                    if index < current {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.ok)
                    } else if index == current {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "circle").foregroundStyle(theme.tertiary)
                    }
                    Text(step.title)
                        .font(.footnote)
                        .foregroundStyle(index <= current ? theme.primary : theme.secondary)
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 10) {
            switch build.state {
            case .done:
                if let id = build.manifest?.id {
                    Button("Open") { openMiniApp(id) }
                        .buttonStyle(.borderedProminent)
                }
                Button("Dismiss") { queue.dismiss(build) }
            case .failed:
                Button("Retry", systemImage: "arrow.clockwise") { queue.retry(build) }
                    .buttonStyle(.borderedProminent)
                Button("Remove") { queue.dismiss(build) }
            case .queued, .writing, .validating:
                Button("Show") { reopen(build) }
                Button("Cancel", role: .destructive) { queue.cancel(build) }
            case .dataAccess, .adding, .cancelled:
                EmptyView()
            }
        }
    }
}
