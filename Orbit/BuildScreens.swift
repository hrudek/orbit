import SwiftUI
import UIKit

extension MiniAppBuild {
    var waitsForAnswer: Bool { state == .handedOff && agentTask?.status == "waiting" }

    var activity: ActivityStatus.Kind? {
        switch state {
        case .cancelled: nil
        case .failed: .failed
        case .done: .ready
        default: waitsForAnswer || asksForAgent ? .waiting : .active
        }
    }

    var headline: String {
        switch state {
        case .done: "\(title) is ready"
        case .failed: "“\(title)” failed"
        case .paused: asksForAgent ? "Choose an agent for “\(title)”" : "“\(title)” is paused"
        default: waitsForAnswer ? "Answer in \(agentName)" : "Building “\(title)”"
        }
    }

    var destination: String { route == .agent ? agentName : "Orbit" }

    var stage: String {
        switch state {
        case .handedOff: agentTask.map { BuildStatusText.threadStatus($0.status) } ?? "Starting \(agentName)"
        default: state.title
        }
    }
}

struct BuildsScreen: View {
    let model: OrbitModel

    var body: some View {
        let builds = model.builds.builds
            .filter { $0.activity != nil }
            .sorted { ($0.activity!, $1.startedAt) < ($1.activity!, $0.startedAt) }
        List(builds) { build in
            NavigationLink(value: OrbitPage.build(build.id)) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(build.title)
                        Text("\(build.destination) · \(build.stage)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if build.activity == .active, build.state != .paused {
                        ProgressView()
                    } else if let kind = build.activity {
                        Image(systemName: kind.symbol)
                            .foregroundStyle(kind == .failed ? Color.red : Color.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .swipeActions {
                if !build.state.isActive {
                    Button("Dismiss") { model.builds.dismiss(build) }
                }
            }
        }
        .overlay {
            if builds.isEmpty {
                ContentUnavailableView("No builds", systemImage: "hammer", description: Text("Apps you send to a coding agent show up here."))
            }
        }
        .navigationTitle("Builds")
    }
}

struct BuildScreen: View {
    let id: UUID
    let model: OrbitModel
    @State private var confirmingCancel = false
    @State private var copied = false
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let build = model.builds.builds.first(where: { $0.id == id }) {
            List {
                Section {
                    status(build)
                }
                Section {
                    actions(build)
                }
                Section("Request") {
                    Text(build.request.instruction)
                        .textSelection(.enabled)
                    if let brief = brief(build) {
                        Button(copied ? "Brief Copied" : "Copy Brief", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = brief
                            copied = true
                            AccessibilityNotification.Announcement("Brief copied").post()
                        }
                    }
                }
            }
            .navigationTitle(build.title)
            .confirmationDialog("Stop this build?", isPresented: $confirmingCancel, titleVisibility: .visible) {
                Button("Stop Build", role: .destructive) {
                    model.builds.cancel(build)
                    dismiss()
                }
            }
        } else {
            ContentUnavailableView("Build finished", systemImage: "hammer")
        }
    }

    @ViewBuilder private func status(_ build: MiniAppBuild) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OrbitSpacing.s) {
            if build.activity == .active, build.state != .paused {
                ProgressView()
            } else if let kind = build.activity {
                Image(systemName: kind.symbol)
                    .foregroundStyle(kind == .failed ? Color.red : Color.primary)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(build.headline)
                    .font(.headline)
                if build.state.isActive {
                    Text("\(build.destination) · \(build.stage)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        if build.waitsForAnswer, build.agentTask?.link == nil {
            Text("Open \(build.agentName) and answer in “\(build.agentTask?.title ?? build.title)”.")
                .foregroundStyle(.secondary)
        }
        if let failure = build.failure {
            Text(failure)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        if let notice = build.notice {
            Text(notice)
                .foregroundStyle(.secondary)
        }
        if build.state == .done, !build.missingAccess.isEmpty {
            Text("It needs access to \(build.missingAccess.map(\.title).formatted(.list(type: .and))).")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func actions(_ build: MiniAppBuild) -> some View {
        if let link = build.agentTask?.link, build.state == .handedOff {
            Link(destination: link) {
                Label(build.waitsForAnswer ? "Answer in \(build.agentName)" : "Open in \(build.agentName)", systemImage: "arrow.up.forward.app")
            }
        }
        switch build.state {
        case .done:
            if let app = build.manifest.flatMap({ model.manifest(id: $0.id) }) {
                Button(app.isWidgetOnly ? "View Widgets" : "Open", systemImage: app.isWidgetOnly ? "square.grid.2x2" : "arrow.up.forward.app") {
                    navigator.open(app)
                }
            }
            if !build.missingAccess.isEmpty {
                NavigationLink("Review Data Access", value: OrbitPage.setup(.permissions))
            }
            dismissButton(build)
        case .failed:
            if model.executor.drafts.contains(where: { $0.id == build.id }) {
                NavigationLink(value: OrbitPage.setup(.executor)) { Label("Finish Publishing", systemImage: "arrow.up.circle") }
            } else {
                Button("Retry with \(build.destination)", systemImage: "arrow.clockwise") { model.builds.retry(build) }
                    .disabled(model.demoMode)
            }
            dismissButton(build)
        case .paused where build.asksForAgent:
            if let choice = build.agentChoice {
                Button("Try \(choice.agent.title) Again", systemImage: "arrow.clockwise") { model.builds.resume(build) }
            }
            ForEach(model.executor.discovery.choices.filter { $0 != build.agentChoice }, id: \.self) { choice in
                Button("Send to \(choice.agent.title) (\(choice.account.label))", systemImage: "paperplane") { model.builds.send(build, to: choice) }
            }
            NavigationLink(value: OrbitPage.setup(.executor)) { Label("Set Up Coding Agents", systemImage: "gearshape") }
            cancelButton
        case .paused:
            Button("Resume", systemImage: "play") { model.builds.resume(build) }
            cancelButton
        case .dataAccess, .adding, .cancelled:
            EmptyView()
        default:
            cancelButton
        }
    }

    private var cancelButton: some View {
        Button("Stop Build", systemImage: "xmark", role: .destructive) { confirmingCancel = true }
            .foregroundStyle(.red)
    }

    private func dismissButton(_ build: MiniAppBuild) -> some View {
        Button("Dismiss", systemImage: "checkmark") {
            model.builds.dismiss(build)
            dismiss()
        }
    }

    private func brief(_ build: MiniAppBuild) -> String? {
        let brief: GatewayBrief? = if let original = build.original {
            model.editSlug(of: original.id).map { .edit(slug: $0) }
        } else {
            build.route == .agent ? .create : .file
        }
        return brief?.text(for: build.request.instruction)
    }
}
