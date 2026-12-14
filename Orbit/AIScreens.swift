import SwiftUI

/// Settings › KI-Anbieter: every provider with its status and the default marked; a provider's details (sign-in or
/// API key, model, connection test, default) are one level down in `AIProviderScreen`. Settings shows the same rows.
struct AIProvidersScreen: View {
    static let onDeviceHint = "Apple Intelligence runs on this device – free and private, but meant for simple apps. Add an API key for more complex apps."
    static let footer = "New apps and changes are made with the default provider. Without an API key, Apple Intelligence steps in when it is available."

    /// Cloud providers first, Apple Intelligence last; a provider added later shows up before it.
    static var ordered: [AIProviderKind] {
        let known: [AIProviderKind] = [.anthropic, .chatgpt, .deepseek]
        return known + AIProviderKind.allCases.filter { !known.contains($0) && $0 != .appleIntelligence } + [.appleIntelligence]
    }

    let model: OrbitModel

    var body: some View {
        OrbitList {
            Section {
                ForEach(Self.ordered) { AIProviderRow(kind: $0, model: model) }
            } footer: {
                Text(Self.footer)
            }
            Section {
            } footer: {
                Text("Die Schlüssel liegen nur im Schlüsselbund dieses iPhones, werden nicht synchronisiert und nicht mit Widgets geteilt. Orbit schickt deine Beschreibung direkt an den Anbieter.")
            }
        }
        .navigationTitle("KI-Anbieter")
    }
}

/// A provider in a list: icon, name, "Default" when it is, and its status; opens the provider's page.
struct AIProviderRow: View {
    let kind: AIProviderKind
    let model: OrbitModel
    @State private var badge: AIProviderBadge?
    @State private var isDefault = false

    var body: some View {
        NavigationLink(value: OrbitDestination.aiProvider(kind)) {
            OrbitSettingsRow(title: kind.title, symbol: kind.symbol, detail: isDefault ? "Default" : nil) {
                if let badge {
                    OrbitBadge(text: badge.text, color: badge.color)
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: model.aiProvider) { reload() }
    }

    /// Keys and the default live in the Keychain and UserDefaults, which SwiftUI does not observe: read them again
    /// whenever the row shows, for example after the provider's page closes.
    private func reload() {
        isDefault = model.aiSettings.provider == kind
        badge = AIProviderBadge(kind, model: model)
    }
}

/// A provider's status in the list and on its page: green when it can run, grey when not set up, red when it is
/// the default but cannot run.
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

/// Settings › KI-Anbieter › one provider: sign-in or API key (Keychain only), model, connection test and
/// "Make default".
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
    @State private var fastSelected = ""
    @State private var fetched: Date?
    @State private var loadingModels = false
    @State private var modelError: String?
    @State private var isDefault = false
    @Environment(\.orbitTheme) private var theme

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
        OrbitList {
            if kind == .appleIntelligence {
                onDeviceSection
            } else {
                accountSection
                Section("Model") { modelRows }
                Section {
                    fastModelRow
                } header: {
                    Text("Fast Model")
                } footer: {
                    Text("Reads what you type on the home screen. The chat continues with the model above.")
                }
                if masked != nil {
                    connectionSection
                }
            }
            defaultSection
            if masked != nil, kind != .chatgpt, kind != .appleIntelligence {
                Section {
                    Button("Schlüssel löschen", role: .destructive, action: deleteKey)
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
            fastSelected = model.fastModel(for: kind)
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
                Text("Nutzt dein ChatGPT-Abo wie Codex CLI. Diese Anmeldung ist von OpenAI nicht offiziell für andere Apps gedacht und kann jederzeit aufhören zu funktionieren.")
            }
        }
    }

    private var connectionSection: some View {
        Section("Connection") {
            Button("Verbindung testen", systemImage: "network", action: testConnection)
                .disabled(test == .running)
            switch test {
            case .idle: EmptyView()
            case .running: ProgressView()
            case .passed: Label("Verbindung klappt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed(let reason): Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
        }
    }

    private var defaultSection: some View {
        Section {
            if isDefault {
                Label("Default provider", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(theme.accent)
            } else {
                Button("Make default", systemImage: "star", action: makeDefault)
            }
        } footer: {
            Text("New apps and changes are made with the default provider.")
        }
    }

    private func makeDefault() {
        model.aiSettings.provider = kind
        model.refreshAIStatus()
        isDefault = true
    }

    @ViewBuilder private var keyRows: some View {
        LabeledContent("API-Schlüssel") {
            Text(masked ?? "Nicht hinterlegt")
                .foregroundStyle(masked == nil ? Color.orange : Color.secondary)
        }
        SecureField(masked == nil ? "Schlüssel einfügen" : "Neuen Schlüssel einfügen", text: $newKey)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(saveKey)
        Button(masked == nil ? "Schlüssel speichern" : "Schlüssel ersetzen", action: saveKey)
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

    /// The live model list, as for the main model; the default is the provider's fast tier in that list.
    private var fastPicker: AIModelPickerState {
        AIModelPickerState(defaultModel: kind.fastModel(in: picker.models), models: picker.models, selected: fastSelected)
    }

    private var fastModelRow: some View {
        Picker("Fast Model", selection: Binding { fastPicker.selection } set: { selection in
            model.aiSettings.setFastModel(fastPicker.modelID(for: selection), for: kind, fallback: kind.fastModel(in: picker.models))
            fastSelected = model.fastModel(for: kind)
        }) {
            ForEach(fastPicker.options) { option in
                Text(option.isDefault ? "\(option.title) (Default)" : option.title).tag(AIModelPickerState.Selection.model(option.id))
            }
            if fastPicker.selection == .custom {
                Text(fastSelected).tag(AIModelPickerState.Selection.custom)
            }
        }
        .pickerStyle(.menu)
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
                fastSelected = model.fastModel(for: kind)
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
        fastSelected = model.fastModel(for: kind)
        fetched = nil
        modelError = nil
    }

    private func update(_ change: () throws -> Void) {
        do {
            try change()
            message = nil
        } catch {
            message = MiniAppComposer.message(for: error)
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
                test = .failed(MiniAppComposer.message(for: error))
            }
            reloadSignIn()
        }
    }

    /// A refresh that failed for good signs ChatGPT out; show that right away.
    private func reloadSignIn() {
        let current = model.apiKeys.maskedKey(for: kind)
        guard current != masked else { return }
        masked = current
        model.refreshAIStatus()
    }
}

/// "Mit ChatGPT anmelden": the device code, copied, the verification page in Safari, and polling until the code is
/// confirmed; returning to Orbit polls at once.
private struct ChatGPTSignInRows: View {
    enum Change { case signedIn, signedOut }

    let session: ChatGPTSession
    let signedIn: Bool
    let changed: (_ change: Change, _ apply: () throws -> Void) -> Void
    @State private var phase = Phase.idle
    @State private var login: Task<Void, Never>?
    @State private var waker = ChatGPTPollWaker()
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
            LabeledContent("Konto", value: account.email ?? "Angemeldet")
            if let plan = account.plan {
                LabeledContent("Abo", value: plan.capitalized)
            }
            Button("Abmelden", role: .destructive) {
                changed(.signedOut) { try session.signOut() }
            }
        } else {
            switch phase {
            case .idle, .failed:
                Button("Mit ChatGPT anmelden", systemImage: "person.crop.circle.badge.checkmark", action: start)
                if case .failed(let reason) = phase {
                    Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            case .requesting:
                ProgressView()
            case .waiting(let code):
                VStack(alignment: .leading, spacing: 6) {
                    Text("Code (kopiert) – auf der Anmeldeseite einfügen:")
                        .foregroundStyle(.secondary)
                    Text(code.userCode)
                        .font(.title.monospaced().weight(.semibold))
                        .textSelection(.enabled)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { waker.poke() }
                }
                Button("Code kopieren", systemImage: "doc.on.doc") { UIPasteboard.general.string = code.userCode }
                Button("Anmeldeseite öffnen", systemImage: "safari") { openURL(ChatGPTAuth.verificationURL) }
                HStack {
                    ProgressView()
                    Text("Warte auf Bestätigung …").foregroundStyle(.secondary)
                }
                Button("Abbrechen", role: .cancel) {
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
            let background = BackgroundAssertion(name: "ChatGPT-Anmeldung")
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
                phase = .failed(MiniAppComposer.message(for: error))
            }
        }
    }
}

/// Keeps a short task running after Orbit leaves the foreground; iOS ends it after about 30 seconds.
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

/// The sheet for "Neue Mini-App" and "Mit KI ändern…".
struct MiniAppComposerSheet: View {
    @Bindable var composer: MiniAppComposer
    let provider: AIProviderKind
    @Bindable var executor: ExecutorService
    /// The saved version of the mini-app being changed, which a sync may have replaced since the sheet opened.
    let current: MiniAppManifest?
    /// The build saved the app with this id: the caller closes the sheet and opens it full screen.
    let open: (String) -> Void
    @State private var t3Instruction: String?
    /// The request being built, shown as the user's message above the build steps.
    @State private var request = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    @FocusState private var focused: Bool
    private let keyboard = KeyboardState.shared

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .scrollContentBackground(.hidden)
        }
        .presentationBackground {
            Rectangle().fill(.regularMaterial).overlay(theme.windowFill)
        }
        .onChange(of: composer.phase, initial: true) { _, phase in
            if phase == .generating {
                request = composer.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if case .finished(let id) = phase { open(id) }
            if phase == .handedOff { dismiss() }
        }
        // While building, swiping down sends the build to the background.
        .onDisappear { composer.sheetClosed() }
        .sheet(isPresented: Binding { t3Instruction != nil } set: { if !$0 { t3Instruction = nil } }) {
            T3TaskSheet(executor: executor, miniApp: composer.original, launched: { dismiss() },
                        instruction: t3Instruction ?? "")
        }
    }

    private var title: String {
        composer.original.map { "Edit \($0.name)" } ?? "New app"
    }

    private var staleWarning: String? {
        guard let original = composer.original, current != original else { return nil }
        return current == nil
            ? "“\(original.name)” was deleted in the meantime. Saving creates it again."
            : "“\(original.name)” changed in the meantime, for example by a sync. Saving creates a conflict that you resolve in the Executor settings."
    }

    @ViewBuilder private var content: some View {
        switch composer.phase {
        case .prompting:
            Form {
                if let staleWarning {
                    Label(staleWarning, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                Section {
                    TextField(composer.original == nil
                              ? "For example: a ring with my steps and today’s weekday"
                              : "For example: show the progress as a bar",
                              text: $composer.instruction, axis: .vertical)
                        .lineLimit(4...10)
                        .focused($focused)
                } header: {
                    Text(composer.original == nil ? "Ask, tell, or build anything" : "What should change?")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(executor.isConnected
                             ? "Simple apps are built right here by \(provider.title) from Orbit’s components. Bigger apps go to T3 Code, which builds and tests them on your server."
                             : "\(provider.title) builds the app from Orbit’s components. Apps only show data Orbit knows.")
                        if provider == .appleIntelligence {
                            Text(AIProvidersScreen.onDeviceHint)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // A tap on the empty part of the sheet hides the keyboard.
            .background { Color.clear.contentShape(.rect).onTapGesture { focused = false } }
            .onAppear { focused = true }
        case .generating:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    RequestBubble(text: request)
                    Label(generatingHeadline, systemImage: "sparkles")
                        .font(.subheadline)
                        .foregroundStyle(theme.primary)
                    if let decision = composer.build?.decision {
                        Text(BuildStatusText.explanation(for: decision))
                            .font(.footnote)
                            .foregroundStyle(theme.secondary)
                    }
                    BuildSteps(state: composer.build?.state ?? .queued)
                    HStack(spacing: 10) {
                        Button("Continue in background", systemImage: "arrow.down.right.and.arrow.up.left") {
                            composer.continueInBackground()
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Cancel build", role: .destructive) { composer.cancel() }
                            .buttonStyle(.bordered)
                    }
                    if composer.canSwitchToT3 {
                        Button("Build with T3 Code instead", systemImage: "terminal") { composer.switchToT3() }
                            .buttonStyle(.bordered)
                    }
                    Text("You can close this sheet; the build keeps running. Follow progress on Home and tap the finished build to open it.")
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                }
                .padding()
            }
        case .finished, .handedOff:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("That didn’t work", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                HStack {
                    Button("Edit request") { composer.back() }
                        .buttonStyle(.bordered)
                    Button("Retry", systemImage: "arrow.clockwise") { composer.retry() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!composer.canSubmit)
                }
            }
        case .missingData(let missing):
            ContentUnavailableView {
                Label("Orbit doesn’t have this data yet", systemImage: "puzzlepiece.extension")
            } description: {
                Text(missing.message)
                if !executor.isConnected {
                    Text("Connect Executor to let T3 Code build the new data source.")
                }
            } actions: {
                if executor.isConnected {
                    Button("Send to T3 Code", systemImage: "paperplane") {
                        t3Instruction = missing.task(for: composer.instruction)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Back") { composer.back() }
                    .buttonStyle(.bordered)
            }
        }
    }

    /// While queued, a retry notice (such as a connection that dropped) says more than "waiting for another build".
    private var generatingHeadline: String {
        guard composer.build?.state == .queued else { return "\(provider.title) is building your app …" }
        return composer.build?.notice ?? "Waiting for another build to finish …"
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { cancelButton }
        ToolbarItem(placement: .confirmationAction) { confirmButton }
        if hasSystemColumn && keyboard.isVisible {
            ToolbarItem(placement: .topBarTrailing) { DismissKeyboardButton() }
        }
        ToolbarItemGroup(placement: .bottomBar) {
            if composer.phase == .prompting, executor.isConnected {
                Button("Send to T3 Code", systemImage: "paperplane") { t3Instruction = composer.instruction }
                    .disabled(!composer.canSubmit)
            }
        }
    }

    /// While building, closing the sheet keeps the build running, so the button says "Close", not "Cancel".
    @ViewBuilder private var cancelButton: some View {
        Button(composer.phase == .generating ? "Close" : "Cancel") { dismiss() }
    }

    @ViewBuilder private var confirmButton: some View {
        switch composer.phase {
        case .prompting where composer.original == nil:
            Button("Build") {
                if composer.submitInBackground() { dismiss() }
            }
            .disabled(!composer.canSubmit)
        case .prompting:
            Button("Change") { composer.submit() }
                .disabled(!composer.canSubmit)
        case .generating, .finished, .failed, .missingData, .handedOff:
            EmptyView()
        }
    }
}

/// The user's request, right-aligned like a sent message.
private struct RequestBubble: View {
    let text: String
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        HStack {
            Spacer(minLength: 40)
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.onAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

/// What building a mini-app does, step by step (`BuildState.steps`, the same list the Builds sheet shows).
struct BuildSteps: View {
    let state: BuildState
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        // The 0-based index of the running step; `done` counts past the last one.
        let done = (state.stepNumber ?? 0) - (state == .done ? 0 : 1)
        let working = state.isRunning
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            ForEach(Array(BuildState.steps.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 8) {
                    if index < done {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(theme.ok)
                    } else if index == done, working {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "circle")
                            .foregroundStyle(theme.tertiary)
                    }
                    Text(step.title)
                        .font(.footnote)
                        .foregroundStyle(index <= done ? theme.primary : theme.secondary)
                }
            }
        }
    }
}
