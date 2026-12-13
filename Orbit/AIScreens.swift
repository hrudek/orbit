import SwiftUI

/// Settings › KI-Anbieter: default provider, Apple Intelligence, API keys (Keychain only) and models.
struct AIProvidersScreen: View {
    static let onDeviceHint = "Apple Intelligence runs on this device – free and private, but meant for simple mini-apps. Add an API key for more complex apps."

    let model: OrbitModel
    @State private var provider: AIProviderKind

    init(model: OrbitModel) {
        self.model = model
        _provider = State(initialValue: model.aiSettings.provider)
    }

    var body: some View {
        Form {
            Section {
                Picker("Standard-Anbieter", selection: $provider) {
                    ForEach(AIProviderKind.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("New mini-apps and changes are made with this provider. Without an API key, Apple Intelligence steps in when it is available.")
            }
            Section {
                let availability = model.onDeviceAvailability
                LabeledContent("Status") {
                    Text(availability == .available ? "Available" : "Not available")
                        .foregroundStyle(availability == .available ? Color.green : Color.orange)
                }
                if let reason = availability.reason {
                    Text(reason).foregroundStyle(.secondary)
                }
            } header: {
                Text(AIProviderKind.appleIntelligence.title)
            } footer: {
                Text(Self.onDeviceHint)
            }
            ForEach(AIProviderKind.remote) { kind in
                AIProviderSection(kind: kind, model: model)
            }
            Section {
            } footer: {
                Text("Die Schlüssel liegen nur im Schlüsselbund dieses iPhones, werden nicht synchronisiert und nicht mit Widgets oder der Tastatur geteilt. Orbit schickt deine Beschreibung direkt an den Anbieter.")
            }
        }
        .navigationTitle("KI-Anbieter")
        .onChange(of: provider) { _, provider in
            model.aiSettings.provider = provider
            model.refreshAIStatus()
        }
    }
}

private struct AIProviderSection: View {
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
        Section(kind.title) {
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
            if masked != nil {
                Button("Verbindung testen", systemImage: "network", action: testConnection)
                    .disabled(test == .running)
                switch test {
                case .idle: EmptyView()
                case .running: ProgressView()
                case .passed: Label("Verbindung klappt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed(let reason): Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                Button("Schlüssel löschen", role: .destructive, action: deleteKey)
            }
            modelRows
            if let message {
                Text(message).foregroundStyle(.red)
            }
        }
        .onAppear {
            masked = model.apiKeys.maskedKey(for: kind)
            let cached = model.modelCache.entry(for: kind)
            picker.models = cached?.models ?? []
            fetched = cached?.fetched
            picker.selected = model.aiSettings.model(for: kind)
            customID = picker.selected
            if masked != nil, cached == nil { refreshModels() }
        }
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
        }
    }
}

/// The sheet for "Neue Mini-App" and "Mit KI ändern…".
struct MiniAppComposerSheet: View {
    @Bindable var composer: MiniAppComposer
    let provider: AIProviderKind
    let snapshot: DataSnapshot
    @Bindable var executor: ExecutorService
    /// The saved version of the mini-app being changed, which a sync may have replaced since the sheet opened.
    let current: MiniAppManifest?
    let save: (MiniAppManifest) -> Void
    @State private var t3Instruction: String?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .interactiveDismissDisabled(composer.phase == .generating || composer.draft != nil)
        .onDisappear { composer.cancel() }
        .sheet(isPresented: Binding { t3Instruction != nil } set: { if !$0 { t3Instruction = nil } }) {
            T3TaskSheet(executor: executor, miniApp: composer.original, launched: { dismiss() },
                        instruction: t3Instruction ?? "")
        }
    }

    private var title: String {
        composer.original.map { "\($0.name) ändern" } ?? "Neue Mini-App"
    }

    private var staleWarning: String? {
        guard let original = composer.original, current != original else { return nil }
        return current == nil
            ? "„\(original.name)“ wurde inzwischen gelöscht. Speichern legt sie neu an."
            : "„\(original.name)“ wurde inzwischen geändert, etwa durch einen Sync. Speichern legt einen Konflikt an, den du in den Executor-Einstellungen auflöst."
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
                    TextField(composer.draft == nil && composer.original == nil
                              ? "Zum Beispiel: Ein Ring mit meinen Schritten und dem heutigen Wochentag"
                              : "Zum Beispiel: Zeig den Fortschritt als Balken",
                              text: $composer.instruction, axis: .vertical)
                        .lineLimit(4...10)
                        .focused($focused)
                } header: {
                    Text(composer.draft == nil && composer.original == nil ? "Beschreibe deine Mini-App" : "Was soll sich ändern?")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(provider.title) erstellt daraus ein Manifest aus Orbits Bausteinen. Mini-Apps zeigen nur Daten, die Orbit kennt, und führen keinen Code aus.")
                        if provider == .appleIntelligence {
                            Text(AIProvidersScreen.onDeviceHint)
                        }
                    }
                }
            }
            .onAppear { focused = true }
        case .generating:
            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                Text("\(provider.title) erstellt die Mini-App …")
                    .foregroundStyle(.secondary)
                Button("Abbrechen", role: .cancel) { composer.cancel() }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .preview:
            if let draft = composer.draft {
                MiniAppDraftPreview(app: draft, snapshot: snapshot)
                    .safeAreaInset(edge: .top) {
                        if staleWarning != nil || executor.isConnected {
                            VStack(alignment: .leading, spacing: 8) {
                                if let staleWarning {
                                    Label(staleWarning, systemImage: "exclamationmark.triangle")
                                        .font(.footnote)
                                        .foregroundStyle(.orange)
                                }
                                if executor.isConnected {
                                    Toggle("In Executor speichern", isOn: $executor.publishMiniApps)
                                }
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .background(.bar)
                        }
                    }
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Das hat nicht geklappt", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Zurück") { composer.back() }
                    .buttonStyle(.bordered)
            }
        case .missingData(let missing):
            ContentUnavailableView {
                Label("Dafür fehlen Orbit noch Daten", systemImage: "puzzlepiece.extension")
            } description: {
                Text(missing.message)
                if !executor.isConnected {
                    Text("Verbinde Executor, um T3 Code die neue Datenquelle bauen zu lassen.")
                }
            } actions: {
                if executor.isConnected {
                    Button("An T3 Code senden", systemImage: "paperplane") {
                        t3Instruction = missing.task(for: composer.instruction)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Zurück") { composer.back() }
                    .buttonStyle(.bordered)
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { cancelButton }
        ToolbarItem(placement: .confirmationAction) { confirmButton }
        ToolbarItemGroup(placement: .bottomBar) {
            if composer.phase == .preview {
                Button("Ändern …", systemImage: "sparkles") { composer.refine() }
            }
            if composer.phase == .prompting, executor.isConnected {
                Button("An T3 Code senden", systemImage: "paperplane") { t3Instruction = composer.instruction }
                    .disabled(!composer.canSubmit)
            }
        }
    }

    @ViewBuilder private var cancelButton: some View {
        switch composer.phase {
        case .prompting where composer.draft != nil:
            Button("Zurück") { composer.back() }
        case .preview:
            Button("Verwerfen", role: .destructive) { dismiss() }
        default:
            Button("Abbrechen") { dismiss() }
        }
    }

    @ViewBuilder private var confirmButton: some View {
        switch composer.phase {
        case .prompting:
            Button(composer.draft == nil && composer.original == nil ? "Erstellen" : "Ändern") { composer.submit() }
                .disabled(!composer.canSubmit)
        case .preview:
            Button("Speichern") {
                if let draft = composer.draft { save(draft) }
            }
        case .generating, .failed, .missingData:
            EmptyView()
        }
    }
}

private struct MiniAppDraftPreview: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MiniAppRow(app: app)
                    MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: timeline.date), tint: app.tintColor)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                        .background(.background.secondary, in: .rect(cornerRadius: 16))
                    if !app.widgets.families.isEmpty {
                        NavigationLink {
                            WidgetGallery(app: app, snapshot: snapshot)
                        } label: {
                            Label("Widgets ansehen", systemImage: "square.grid.2x2")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
        }
    }
}
