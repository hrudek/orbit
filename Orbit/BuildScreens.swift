import SwiftUI

/// The small pill on home while builds run in the background: "Sleep · building" with a sparkle (Orbit) or a
/// terminal (coding agent), "Sleep is ready", "Sleep · failed". The name comes first and truncates; tapping opens the
/// finished app, the failure or the running build's status; with several, the Builds list.
struct BuildPill: View {
    let queue: BuildQueue
    let open: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        if let build = featured {
            Button(action: open) {
                OrbitIsland(text: build.title, detail: BuildStatusText.pillDetail(for: build.state),
                            badge: queue.background.count > 1 ? "+\(queue.background.count - 1)" : nil) {
                    icon(for: build)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows your app builds")
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// A running build first, then a waiting or paused one, then a failed one, then a finished one.
    private var featured: MiniAppBuild? {
        let builds = queue.background
        return builds.first { $0.state.isRunning || ($0.state == .handedOff && !$0.waitsForAnswer) }
            ?? builds.first { $0.state.isActive }
            ?? builds.first { $0.failure != nil } ?? builds.first
    }

    @ViewBuilder private func icon(for build: MiniAppBuild) -> some View {
        switch build.state {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.ok)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .paused: Image(systemName: "pause.circle").foregroundStyle(theme.secondary)
        case .queued: Image(systemName: "clock").foregroundStyle(theme.secondary)
        case .handedOff where build.waitsForAnswer:
            Image(systemName: "bubble.left.and.exclamationmark.bubble.right").foregroundStyle(.orange)
                .accessibilityLabel("\(build.agentName) is waiting for an answer")
        default:
            Image(systemName: BuildStatusText.symbol(for: build.route))
                .foregroundStyle(theme.secondary)
                .symbolEffect(.pulse, options: .repeating)
                .accessibilityLabel(build.route == .agent ? build.agentName : "Orbit")
        }
    }
}

/// The island at the top of home: one short line in a capsule, for running builds and for instant results such as
/// "Shortcut created".
struct OrbitIsland<Icon: View>: View {
    let text: String
    /// After the text, never truncated: the text gives way.
    var detail: String?
    var badge: String?
    @ViewBuilder let icon: Icon
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            icon
            HStack(spacing: 4) {
                Text(text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let detail {
                    Text(detail)
                        .fixedSize()
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(theme.primary)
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
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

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
            if voiceOver { AccessibilityNotification.Announcement(result.text).post() }
            try? await Task.sleep(for: .seconds(voiceOver ? OrbitMotion.toastAccessible : OrbitMotion.toast))
            if !Task.isCancelled { dismiss() }
        }
    }
}

/// The fast model reads a typed prompt: a tap shows the chat while it works.
struct WorkingPill: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            OrbitIsland(text: "Working …") {
                ProgressView().controlSize(.small)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the chat")
        .transition(.move(edge: .top).combined(with: .opacity))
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
    @State private var agentStatus: MiniAppBuild?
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
                    BuildRow(build: build, queue: queue, reopen: { build in
                        if build.route == .agent { agentStatus = build } else { composer = makeComposer(build) }
                    }, openMiniApp: openMiniApp, openDataAccess: openDataAccess)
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
        .sheet(item: $agentStatus) { build in
            AgentBuildSheet(build: build, queue: queue, openMiniApp: openMiniApp)
        }
        .presentationBackground {
            Rectangle().fill(.regularMaterial).overlay(theme.windowFill)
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
                OrbitBadge(text: stateTitle, color: stateColor)
                    .fixedSize()
            }
            if build.waitsForAnswer {
                Label("\(build.agentName) needs an answer from you in its thread.", systemImage: "bubble.left")
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
            } else if build.state == .handedOff {
                Label("\(build.agentName) builds and tests it on your server.", systemImage: "terminal")
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
            } else if build.state != .done, build.state != .paused, build.failure == nil {
                BuildSteps(state: build.state)
            }
            if let failure = build.failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            } else if let notice = build.notice, build.route == .orbit {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
            }
            if build.state == .done, !build.missingAccess.isEmpty {
                Button("Allow \(build.missingAccess.map(\.title).joined(separator: ", "))", systemImage: "hand.raised.fill",
                       action: openDataAccess)
                    .font(.footnote)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { actions }
                VStack(alignment: .leading, spacing: OrbitSpacing.xs) { actions }
            }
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

    private var stateTitle: String {
        switch build.state {
        case .done: "Ready"
        case .failed: "Failed"
        case .handedOff where build.waitsForAnswer: "Waiting"
        case .handedOff: build.agentTask.map { BuildStatusText.threadStatus($0.status) } ?? "Starting"
        case .paused: "Paused"
        default: build.state.isRunning ? "Building" : build.state.title
        }
    }

    private var stateColor: Color {
        switch build.state {
        case .handedOff where build.waitsForAnswer: .orange
        case .done: theme.ok
        case .failed: .orange
        case .paused, .queued, .cancelled: theme.secondary
        default: theme.accent
        }
    }

    private var subtitle: String {
        let time = (build.finishedAt ?? build.startedAt).formatted(date: .omitted, time: .shortened)
        return "\(time) · \(MiniAppBuild.shortTitle(build.request.instruction))"
    }

    @ViewBuilder private var actions: some View {
        Group {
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
                if build.route == .agent {
                    Button("Details") { reopen(build) }
                }
                Button("Remove") { queue.dismiss(build) }
            case .paused:
                Button("Resume", systemImage: "play.fill") { queue.resume(build) }
                    .buttonStyle(.borderedProminent)
                Button("Cancel", role: .destructive) { queue.cancel(build) }
            case .queued, .writing, .validating, .handedOff:
                Button("Show") { reopen(build) }
                Button("Cancel", role: .destructive) { queue.cancel(build) }
            case .dataAccess, .adding, .cancelled:
                EmptyView()
            }
        }
    }
}

/// The status of a build a coding agent runs: where and why, the thread, and "Build in Orbit instead".
struct AgentBuildSheet: View {
    let build: MiniAppBuild
    let queue: BuildQueue
    let openMiniApp: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(build.request.instruction)
                        .font(.callout)
                        .foregroundStyle(theme.primary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .orbitSurface(.field, radius: 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Label(headline, systemImage: symbol)
                            .font(.headline)
                            .foregroundStyle(theme.primary)
                        if let decision = build.decision {
                            Text(BuildStatusText.explanation(for: decision, agent: build.codingAgent ?? .t3Code))
                                .font(.subheadline)
                                .foregroundStyle(theme.secondary)
                        }
                    }
                    if let task = build.agentTask {
                        HStack {
                            Text(BuildStatusText.threadStatus(task.status))
                                .font(.footnote)
                                .foregroundStyle(theme.secondary)
                            Spacer()
                            if let link = task.link {
                                Link("Open in \(build.agentName)", destination: link)
                                    .font(.footnote)
                            }
                        }
                    } else if build.state == .handedOff {
                        ProgressView("Starting \(build.agentName) …")
                            .font(.footnote)
                    }
                    if let failure = build.failure {
                        Text(failure)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    if let notice = build.notice {
                        Label(notice, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(theme.secondary)
                    }
                    actions
                }
                .padding()
            }
            .navigationTitle(build.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground {
            Rectangle().fill(.regularMaterial).overlay(theme.windowFill)
        }
        // Switched to Orbit: the build left this sheet.
        .onChange(of: build.route) { _, route in
            if route != .agent { dismiss() }
        }
    }

    private var headline: String {
        switch build.state {
        case .done: "\(build.title) is ready"
        case .failed: "That didn’t work"
        default: BuildStatusText.title(for: .agent, agent: build.codingAgent ?? .t3Code)
        }
    }

    private var symbol: String {
        switch build.state {
        case .done: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        default: "terminal"
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if build.state == .done, let id = build.manifest?.id {
                Button("Open") {
                    dismiss()
                    openMiniApp(id)
                }
                .buttonStyle(.borderedProminent)
            }
            if case .failed = build.state {
                Button("Retry with \((queue.agent?.agent ?? build.codingAgent ?? .t3Code).title)", systemImage: "arrow.clockwise") { queue.retry(build) }
                    .buttonStyle(.borderedProminent)
            }
            if queue.canSwitch(build) {
                Button("Build in Orbit instead", systemImage: "sparkles") { queue.switchRoute(build) }
                    .buttonStyle(.bordered)
            }
            if build.state.isActive {
                Button("Cancel build", role: .destructive) {
                    queue.cancel(build)
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
        }
        .font(.subheadline)
    }
}

private extension MiniAppBuild {
    /// The agent stopped to ask the person something: nothing runs until they answer.
    var waitsForAnswer: Bool { state == .handedOff && agentTask?.status == "waiting" }
}
