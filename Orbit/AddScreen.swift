import SwiftUI
import UIKit

struct AddScreen: View {
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator

    var body: some View {
        List {
            Section {
                NavigationLink(value: OrbitPage.describe(nil)) {
                    AddRow(title: "Describe an Idea", detail: "Make a brief for any AI tool, or send it to your coding agent.", symbol: "text.bubble")
                }
                NavigationLink(value: OrbitPage.importFile) {
                    AddRow(title: "Paste JSON", detail: "Bring back what the tool made.", symbol: "doc.on.clipboard")
                }
                ChooseFileButton {
                    AddRow(title: "Choose File", detail: "Open a saved .json file.", symbol: "folder")
                }
                Button { navigator.addShortcut() } label: {
                    AddRow(title: "Add Shortcut", detail: "Open another app, a link or an Apple shortcut.", symbol: "arrow.up.forward.app")
                }
            }
            .foregroundStyle(Color.primary)
            if !model.builds.builds.isEmpty {
                Section {
                    NavigationLink(value: OrbitPage.builds) {
                        LabeledContent("Builds", value: "\(model.builds.builds.count)")
                    }
                }
            }
            Section {
                ExecutorRow(model: model)
            } header: {
                Text("Executor")
            }
        }
        .navigationTitle("Add")
        .toolbar { CloseButton(navigator: navigator) }
    }
}

struct CloseButton: ToolbarContent {
    let navigator: Navigator

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(role: .close) { navigator.sheet = nil }
        }
    }
}

private struct AddRow: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Color.orbitInk)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct ExecutorRow: View {
    let model: OrbitModel

    private var executor: ExecutorService { model.executor }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                state
                Spacer(minLength: OrbitSpacing.s)
                action
            }
            VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
                state
                action
            }
        }
    }

    private var state: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(executor.needsSignIn ? "Signed out" : executor.isConnected ? executor.organization ?? "Connected" : "Not connected")
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var detail: String {
        if executor.isSyncing { return "Syncing…" }
        if executor.needsSignIn { return "Your apps stay on this iPhone." }
        guard executor.isConnected else { return "Syncs the apps you deploy." }
        if executor.syncFailure == .offline { return "Offline" }
        if executor.syncFailure != nil { return "Couldn’t sync" }
        return executor.lastSync.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Not synced yet"
    }

    @ViewBuilder private var action: some View {
        if executor.isConnected {
            Button("Sync Now") { Task { await model.syncNow() } }
                .buttonStyle(.bordered)
                .disabled(executor.isSyncing)
        } else {
            NavigationLink(executor.needsSignIn ? "Sign In Again" : "Connect", value: OrbitPage.setup(.executor))
                .fixedSize()
        }
    }
}

struct DescribeScreen: View {
    let target: String?
    let model: OrbitModel
    @FocusState private var focused: Bool
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let app = target.flatMap(model.manifest(id:))
        let text = Binding { navigator.ideas[target ?? "", default: ""] } set: { navigator.ideas[target ?? ""] = $0 }
        let empty = text.wrappedValue.allSatisfy(\.isWhitespace)
        let lost = target != nil && target.flatMap(model.editSlug(of:)) == nil
        List {
            if lost { LostTarget(text: text.wrappedValue) }
            Section {
                TextField("Your idea", text: text, prompt: Text(target == nil ? "Show my next meeting and how long I have to get there." : "Show the progress as a bar."),
                          axis: .vertical)
                    .lineLimit(5...14)
                    .focused($focused)
            } header: {
                Text(target == nil ? "What should it show or do?" : "What should change?")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .textCase(nil)
            }
            Section {
                NavigationLink("Continue", value: OrbitPage.brief(target))
                    .disabled(empty || lost)
                if !empty {
                    Button("Discard Text", role: .destructive) { text.wrappedValue = "" }
                        .foregroundStyle(.red)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(target == nil ? "Describe an Idea" : app.map { "Change \($0.name)" } ?? "Change App")
        .onAppear { if empty { focused = true } }
    }
}

private struct LostTarget: View {
    let text: String

    var body: some View {
        Section {
            Label("This app is no longer in Orbit, so it can’t be changed. Your text is still here.", systemImage: "exclamationmark.triangle")
            Button("Copy Text", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
        }
    }
}

struct BriefScreen: View {
    let target: String?
    let model: OrbitModel
    @State private var deploys: Bool
    @State private var copied = false
    @State private var briefShown = false
    @State private var confirmingAgent = false
    @State private var showsGenerator = false
    @State private var failure: String?
    @Environment(Navigator.self) private var navigator

    init(target: String?, model: OrbitModel) {
        self.target = target
        self.model = model
        _deploys = State(initialValue: target != nil)
    }

    private var app: MiniAppManifest? { target.flatMap(model.manifest(id:)) }
    private var idea: String { navigator.ideas[target ?? "", default: ""] }
    private var executor: ExecutorService { model.executor }
    private var brief: String? {
        let brief: GatewayBrief? = if let target { model.editSlug(of: target).map { .edit(slug: $0) } } else { deploys ? .create : .file }
        return brief?.text(for: idea)
    }

    var body: some View {
        List {
            if let brief {
                tools(brief)
                agent
                generator
            } else {
                LostTarget(text: idea)
            }
        }
        .navigationTitle(target == nil ? "Choose a Tool" : app.map { "Change \($0.name)" } ?? "Change App")
        .navigationDestination(isPresented: $briefShown) { BriefText(text: brief ?? "") }
        .alert("Couldn’t start the build", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    @ViewBuilder private func tools(_ brief: String) -> some View {
        Section {
            if executor.isConnected, target == nil {
                Picker("The tool returns", selection: $deploys) {
                    Text("JSON file").tag(false)
                    Text("Deployed app").tag(true)
                }
                .onChange(of: deploys) { copied = false }
            }
            Button(copied ? "Brief Copied" : "Copy Brief", systemImage: copied ? "checkmark" : "doc.on.doc") { copy(brief) }
                .fontWeight(.semibold)
            ShareLink(item: brief) { Label("Share", systemImage: "square.and.arrow.up") }
            Button("View Brief", systemImage: "doc.text") { briefShown = true }
            if !deploys, !FormatFiles.urls.isEmpty {
                ShareLink(items: FormatFiles.urls) { Label("Share Format Files", systemImage: "curlybraces") }
            }
        } header: {
            Text("Use any tool")
        } footer: {
            Text(deploys
                 ? "Paste this into a tool that is linked to your Executor, and approve the deployment there. Then sync; it appears under New in the Library."
                 : "Paste this into Claude, ChatGPT, T3 Code, or another tool. Bring the JSON back here.")
        }
        if copied {
            Section("When it is done") {
                if deploys {
                    Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") { Task { await model.syncNow() } }
                        .disabled(executor.isSyncing)
                } else {
                    NavigationLink(value: OrbitPage.importFile) { Label("Paste JSON", systemImage: "doc.on.clipboard") }
                    ChooseFileButton { Label("Choose File", systemImage: "folder") }
                }
            }
        }
    }

    @ViewBuilder private var agent: some View {
        let agent = executor.codingAgent
        Section {
            if !executor.isConnected {
                NavigationLink(executor.needsSignIn ? "Sign In Again" : "Connect Executor", value: OrbitPage.setup(.executor))
            } else if executor.canBuildWithAgent {
                Button("Send to \(agent.title)", systemImage: "paperplane") { confirmingAgent = true }
                    .disabled(model.demoMode)
                    .confirmationDialog("Send to \(agent.title)?", isPresented: $confirmingAgent, titleVisibility: .visible) {
                        Button("Send") { send { model.builds.enqueueAgent($0, original: app) } }
                    } message: {
                        Text("This agent will build and publish to Executor.")
                    }
                if let account = executor.discovery.account(agent) {
                    LabeledContent("Account", value: account.label)
                }
            } else if executor.isDetecting {
                HStack(spacing: OrbitSpacing.xs) {
                    ProgressView()
                    Text("Checking coding agent…").foregroundStyle(.secondary)
                }
            } else {
                NavigationLink("Set up \(agent.title)", value: OrbitPage.setup(.executor))
            }
        } header: {
            Text("Send directly")
        } footer: {
            Text(executor.isConnected ? "This agent will build and publish to Executor." : "Connected to Executor, Orbit can send the idea straight to your coding agent.")
        }
    }

    @ViewBuilder private var generator: some View {
        if executor.isConnected, let provider = model.aiProvider, canBuildInOrbit(with: provider) {
            Section {
                DisclosureGroup("Build in Orbit", isExpanded: $showsGenerator) {
                    Text("\(provider.title) writes a simple app from Orbit’s components and publishes it to \(executor.organization ?? "Executor").")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Build with \(provider.title)") {
                        do {
                            let generator = try model.makeGenerator()
                            send { model.builds.enqueue($0, original: app, generator: generator) }
                        } catch {
                            failure = BuildStatusText.message(for: error)
                        }
                    }
                    .disabled(model.demoMode)
                }
            }
        }
    }

    private func canBuildInOrbit(with provider: AIProviderKind) -> Bool {
        guard let app else { return true }
        return !executor.needsAgent(app.id) && (provider != .appleIntelligence || !(app.isWebApp || app.isWidgetOnly))
    }

    private func copy(_ brief: String) {
        UIPasteboard.general.string = brief
        copied = true
        AccessibilityNotification.Announcement("Brief copied").post()
    }

    private func send(_ enqueue: (MiniAppRequest) -> MiniAppBuild) {
        let text = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, brief != nil else { return }
        let build = enqueue(MiniAppRequest(instruction: text, current: app,
                                           target: app.map { .replace(id: $0.id, version: $0.version) } ?? .new(existingIDs: model.reservedMiniAppIDs)))
        navigator.ideas[target ?? ""] = nil
        navigator.addPath = [.build(build.id)]
    }
}

private struct BriefText: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(OrbitSpacing.l)
        }
        .navigationTitle("Brief")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private enum FormatFiles {
    static let urls = [("miniapp-format", "md"), ("miniapp.schema", "json")].compactMap {
        Bundle.main.url(forResource: $0.0, withExtension: $0.1)
    }
}
