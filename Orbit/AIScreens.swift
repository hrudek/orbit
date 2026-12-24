import SwiftUI

struct AIProvidersScreen: View {
    static let onDeviceHint = "Apple Intelligence runs on this device – free and private, but meant for simple apps. Add an API key for more complex apps."
    static let footer = "Build in Orbit uses the default provider. Without an API key, Apple Intelligence steps in when it is available."

    static var ordered: [AIProviderKind] {
        let known: [AIProviderKind] = [.anthropic, .chatgpt, .deepseek]
        return known + AIProviderKind.allCases.filter { !known.contains($0) && $0 != .appleIntelligence } + [.appleIntelligence]
    }

    let model: OrbitModel

    var body: some View {
        List {
            Section {
                ForEach(Self.ordered) { AIProviderRow(kind: $0, model: model) }
            } footer: {
                Text(Self.footer)
            }
            Section {
            } footer: {
                Text("Keys stay in this iPhone’s Keychain: they are not synced and not shared with widgets. Orbit sends your request straight to the provider.")
            }
        }
        .navigationTitle("AI Providers")
    }
}

struct AIProviderRow: View {
    let kind: AIProviderKind
    let model: OrbitModel
    @State private var badge: AIProviderBadge?
    @State private var isDefault = false

    var body: some View {
        NavigationLink(value: OrbitPage.aiProvider(kind)) {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                        if isDefault {
                            Text("Default")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: kind.symbol)
                }
                Spacer(minLength: OrbitSpacing.xs)
                if let badge {
                    Text(badge.text)
                        .foregroundStyle(badge.color)
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: model.aiProvider) { reload() }
    }

    // SwiftUI does not observe the Keychain or UserDefaults, so read them again whenever the row shows.
    private func reload() {
        isDefault = model.aiSettings.provider == kind
        badge = AIProviderBadge(kind, model: model)
    }
}

@MainActor
struct AIProviderBadge {
    let text: String
    let color: Color

    init(_ kind: AIProviderKind, model: OrbitModel) {
        let ready: Bool
        switch kind {
        case .appleIntelligence:
            ready = model.onDeviceAvailability == .available
            text = ready ? "Available" : "Not available"
        case .chatgpt:
            ready = model.apiKeys.maskedKey(for: kind) != nil
            text = ready ? "Signed in" : "Not set up"
        default:
            ready = model.apiKeys.maskedKey(for: kind) != nil
            text = ready ? "API key set" : "Not set up"
        }
        color = ready ? Color.green : model.aiSettings.provider == kind ? Color.red : Color.secondary
    }
}

extension AIProviderKind {
    var symbol: String {
        switch self {
        case .anthropic: "asterisk"
        case .chatgpt: "bubble.left.and.text.bubble.right"
        case .appleIntelligence: "apple.intelligence"
        default: "cpu"
        }
    }
}

struct AIProviderScreen: View {
    let kind: AIProviderKind
    let model: OrbitModel
    @State private var masked: String?
    @State private var newKey = ""
    @State private var test = TestState.idle
    @State private var message: String?
    @State private var picker: AIModelPickerState
    @State private var editingCustomID = false
    @State private var customID = ""
    @State private var fetched: Date?
    @State private var loadingModels = false
    @State private var modelError: String?
    @State private var isDefault = false
    @State private var confirmingDeleteKey = false

    enum TestState: Equatable {
        case idle, running, passed
        case failed(String)
    }

    init(kind: AIProviderKind, model: OrbitModel) {
        self.kind = kind
        self.model = model
        _picker = State(initialValue: AIModelPickerState(defaultModel: kind.defaultModel, models: [], selected: kind.defaultModel))
    }

    var body: some View {
        List {
            if kind == .appleIntelligence {
                onDeviceSection
            } else {
                accountSection
                Section("Model") { modelRows }
                if masked != nil {
                    connectionSection
                }
            }
            defaultSection
            if masked != nil, kind != .chatgpt, kind != .appleIntelligence {
                Section {
                    Button("Delete API Key", role: .destructive) { confirmingDeleteKey = true }
                        .confirmationDialog("Delete the \(kind.title) API key?", isPresented: $confirmingDeleteKey,
                                            titleVisibility: .visible) {
                            Button("Delete API Key", role: .destructive, action: deleteKey)
                        } message: {
                            Text("Orbit can’t use \(kind.title) until you add a key again.")
                        }
                }
            }
        }
        .navigationTitle(kind.title)
        .onAppear {
            isDefault = model.aiSettings.provider == kind
            guard kind != .appleIntelligence else { return }
            masked = model.apiKeys.maskedKey(for: kind)
            let cached = model.modelCache.entry(for: kind)
            picker.models = cached?.models ?? []
            fetched = cached?.fetched
            picker.selected = model.aiSettings.model(for: kind)
            customID = picker.selected
            if masked != nil, cached == nil { refreshModels() }
        }
    }

    private var onDeviceSection: some View {
        Section {
            let availability = model.onDeviceAvailability
            LabeledContent("Status") {
                Text(availability == .available ? "Available" : "Not available")
                    .foregroundStyle(availability == .available ? Color.green : Color.orange)
            }
            if let reason = availability.reason {
                Text(reason).foregroundStyle(.secondary)
            }
        } footer: {
            Text(AIProvidersScreen.onDeviceHint)
        }
    }

    private var accountSection: some View {
        Section {
            if kind == .chatgpt {
                ChatGPTSignInRows(session: ChatGPTSession(keys: model.apiKeys), signedIn: masked != nil) { change, apply in
                    update(apply)
                    if change == .signedIn { refreshModels() } else { clearModels() }
                }
            } else {
                keyRows
            }
            if let message {
                Text(message).foregroundStyle(.red)
            }
        } header: {
            Text(kind == .chatgpt ? "Account" : "API key")
        } footer: {
            if kind == .chatgpt {
                Text("Uses your ChatGPT subscription, like Codex CLI. OpenAI does not officially support this sign-in for other apps, so it may stop working at any time.")
            }
        }
    }

    private var connectionSection: some View {
        Section("Connection") {
            Button("Test Connection", systemImage: "network", action: testConnection)
                .disabled(test == .running)
            switch test {
            case .idle: EmptyView()
            case .running: ProgressView()
            case .passed: Label("Connection works", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed(let reason): Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
        }
    }

    private var defaultSection: some View {
        Section {
            if isDefault {
                Label("Default provider", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
            } else {
                Button("Make Default", systemImage: "star", action: makeDefault)
            }
        } footer: {
            Text("Build in Orbit uses the default provider.")
        }
    }

    private func makeDefault() {
        model.aiSettings.provider = kind
        model.refreshAIStatus()
        isDefault = true
    }

    @ViewBuilder private var keyRows: some View {
        LabeledContent("API key") {
            Text(masked ?? "Not set")
                .foregroundStyle(masked == nil ? Color.orange : Color.secondary)
        }
        SecureField(masked == nil ? "Paste key" : "Paste new key", text: $newKey)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(saveKey)
        Button(masked == nil ? "Save Key" : "Replace Key", action: saveKey)
            .disabled(APIKeyMask.normalized(newKey).isEmpty)
    }

    @ViewBuilder private var modelRows: some View {
        Picker("Model", selection: Binding {
            editingCustomID ? .custom : picker.selection
        } set: { selection in
            editingCustomID = selection == .custom
            selectModel(picker.modelID(for: selection))
        }) {
            ForEach(picker.options) { option in
                Text(option.isDefault ? "\(option.title) (Default)" : option.title).tag(AIModelPickerState.Selection.model(option.id))
            }
            Text("Custom Model ID …").tag(AIModelPickerState.Selection.custom)
        }
        .pickerStyle(.menu)
        if editingCustomID || picker.selection == .custom {
            TextField("Model ID", text: $customID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: customID) { _, value in selectModel(value) }
        }
        if masked != nil {
            Button("Refresh Models", systemImage: "arrow.clockwise", action: refreshModels)
                .disabled(loadingModels)
            if loadingModels {
                ProgressView()
            } else if let modelError {
                Label(modelError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else if let fetched {
                Text("Updated \(fetched.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func selectModel(_ id: String) {
        model.aiSettings.setModel(id, for: kind)
        picker.selected = model.aiSettings.model(for: kind)
        if !editingCustomID { customID = picker.selected }
    }

    private func refreshModels() {
        loadingModels = true
        modelError = nil
        Task {
            do {
                picker.models = try await model.refreshModels(kind)
                fetched = .now
            } catch {
                let reason = AIModelPickerState.message(for: error)
                modelError = picker.models.isEmpty ? reason : "\(reason) Showing the last loaded list."
            }
            loadingModels = false
            reloadSignIn()
        }
    }

    private func saveKey() {
        let key = APIKeyMask.normalized(newKey)
        guard !key.isEmpty else { return }
        update { try model.apiKeys.setKey(key, for: kind) }
        newKey = ""
        if masked != nil { refreshModels() }
    }

    private func deleteKey() {
        update { try model.apiKeys.deleteKey(for: kind) }
        clearModels()
    }

    private func clearModels() {
        model.modelCache.clear(kind)
        picker.models = []
        fetched = nil
        modelError = nil
    }

    private func update(_ change: () throws -> Void) {
        do {
            try change()
            message = nil
        } catch {
            message = BuildStatusText.message(for: error)
        }
        masked = model.apiKeys.maskedKey(for: kind)
        test = .idle
        model.refreshAIStatus()
    }

    private func testConnection() {
        test = .running
        Task {
            do {
                try await model.makeProvider(kind).testConnection()
                test = .passed
            } catch {
                test = .failed(BuildStatusText.message(for: error))
            }
            reloadSignIn()
        }
    }

    private func reloadSignIn() {
        let current = model.apiKeys.maskedKey(for: kind)
        guard current != masked else { return }
        masked = current
        model.refreshAIStatus()
    }
}

private struct ChatGPTSignInRows: View {
    enum Change { case signedIn, signedOut }

    let session: ChatGPTSession
    let signedIn: Bool
    let changed: (_ change: Change, _ apply: () throws -> Void) -> Void
    @State private var phase = Phase.idle
    @State private var login: Task<Void, Never>?
    @State private var waker = ChatGPTPollWaker()
    @State private var confirmingSignOut = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    enum Phase: Equatable {
        case idle, requesting
        case waiting(ChatGPTDeviceCode)
        case failed(String)
    }

    init(session: ChatGPTSession, signedIn: Bool, changed: @escaping (Change, () throws -> Void) -> Void) {
        self.session = session
        self.signedIn = signedIn
        self.changed = changed
    }

    var body: some View {
        if signedIn, let account = session.stored() {
            LabeledContent("Account", value: account.email ?? "Signed in")
            if let plan = account.plan {
                LabeledContent("Plan", value: plan.capitalized)
            }
            Button("Sign Out", role: .destructive) { confirmingSignOut = true }
                .confirmationDialog("Sign out of ChatGPT?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) {
                        changed(.signedOut) { try session.signOut() }
                    }
                } message: {
                    Text("Orbit can’t use ChatGPT until you sign in again.")
                }
        } else {
            switch phase {
            case .idle, .failed:
                Button("Sign in with ChatGPT", systemImage: "person.crop.circle.badge.checkmark", action: start)
                if case .failed(let reason) = phase {
                    Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            case .requesting:
                ProgressView()
            case .waiting(let code):
                VStack(alignment: .leading, spacing: 6) {
                    Text("Code (copied) – paste it on the sign-in page:")
                        .foregroundStyle(.secondary)
                    Text(code.userCode)
                        .font(.title.monospaced().weight(.semibold))
                        .textSelection(.enabled)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { waker.poke() }
                }
                Button("Copy Code", systemImage: "doc.on.doc") { UIPasteboard.general.string = code.userCode }
                Button("Open Sign-In Page", systemImage: "safari") { openURL(ChatGPTAuth.verificationURL) }
                HStack {
                    ProgressView()
                    Text("Waiting for confirmation …").foregroundStyle(.secondary)
                }
                Button("Cancel", role: .cancel) {
                    login?.cancel()
                    phase = .idle
                }
            }
        }
    }

    private func start() {
        phase = .requesting
        let waker = waker
        login = Task {
            let flow = ChatGPTDeviceLogin(sleep: { try await waker.sleep($0) })
            let background = BackgroundAssertion(name: "ChatGPT sign-in")
            defer { background.end() }
            do {
                let code = try await flow.start()
                UIPasteboard.general.string = code.userCode
                phase = .waiting(code)
                openURL(ChatGPTAuth.verificationURL)
                let credentials = try await flow.complete(code)
                changed(.signedIn) { try session.save(credentials) }
                phase = .idle
            } catch is CancellationError {
                phase = .idle
            } catch {
                phase = .failed(BuildStatusText.message(for: error))
            }
        }
    }
}

// iOS ends this background task after about 30 seconds.
@MainActor private final class BackgroundAssertion {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
