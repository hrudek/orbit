import AuthenticationServices
import SwiftUI

/// Settings › Executor: sign-in, mini-app sync, publishing and the T3 Code tasks.
struct ExecutorScreen: View {
    @Bindable var executor: ExecutorService
    @State private var token = ""
    @State private var signingIn = false
    @State private var confirmDisconnect = false
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    Text(statusText)
                        .foregroundStyle(executor.needsSignIn ? Color.orange : executor.isConnected ? Color.green : Color.secondary)
                }
                if let organization = executor.account?.organization {
                    LabeledContent("Organisation", value: organization)
                }
                if let approvals = executor.account?.approvalTitle {
                    LabeledContent("Freigaben", value: approvals)
                }
                if let error = executor.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("Orbit holt Mini-Apps aus der App „Orbit“ in Executor und startet Aufgaben in T3 Code. Die Anmeldung liegt nur im Schlüsselbund dieses iPhones.")
            }
            if executor.isConnected {
                connectedSections
            } else {
                signInSections
            }
        }
        .navigationTitle("Executor")
        .refreshable {
            await executor.sync()
            await executor.refreshTasks()
        }
        .task {
            await executor.refreshAccount()
            await executor.refreshTasks()
        }
        .confirmationDialog("Von Executor trennen?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Trennen", role: .destructive) { Task { await executor.disconnect() } }
        } message: {
            Text("Synchronisierte Mini-Apps bleiben auf dem iPhone.")
        }
    }

    private var statusText: String {
        if executor.needsSignIn { return "Nicht verbunden – erneut anmelden" }
        return switch executor.connection {
        case .disconnected: "Nicht verbunden"
        case .oauth: "Verbunden"
        case .personalToken: "Verbunden (persönliches Token)"
        }
    }

    @ViewBuilder private var signInSections: some View {
        Section {
            Button("Mit Executor verbinden", systemImage: "person.badge.key", action: signIn)
                .disabled(signingIn)
            if signingIn { ProgressView() }
        } footer: {
            Text("Wähle bei der Anmeldung die Verbindung „Orbit iPhone“ mit den Apps Orbit und T3 Code. Orbit sieht dann nur diese beiden Apps.")
        }
        Section {
            SecureField("Token einfügen", text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Token speichern") {
                let value = APIKeyMask.normalized(token)
                token = ""
                Task { await executor.usePersonalToken(value) }
            }
            .disabled(APIKeyMask.normalized(token).isEmpty)
        } header: {
            Text("Persönliches Token")
        } footer: {
            Text("Ersatz, falls die Anmeldung nicht klappt: Executor › Kontoeinstellungen › Tokens. Ein persönliches Token hat alle Rechte deines Kontos und lässt sich nicht auf Orbit und T3 Code beschränken.")
        }
    }

    @ViewBuilder private var connectedSections: some View {
        Section {
            Button("Jetzt synchronisieren", systemImage: "arrow.triangle.2.circlepath") {
                Task { await executor.sync() }
            }
            .disabled(executor.isSyncing)
            LabeledContent("Zuletzt") {
                if executor.isSyncing {
                    ProgressView()
                } else if let lastSync = executor.lastSync {
                    Text(lastSync, format: .dateTime.day().month().hour().minute())
                } else {
                    Text("Noch nie")
                }
            }
            if let report = executor.lastReport {
                Text(Self.summary(of: report))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Toggle("In Executor speichern", isOn: $executor.publishMiniApps)
        } header: {
            Text("Mini-Apps")
        } footer: {
            Text("Orbit synchronisiert beim Öffnen. Mini-Apps, die du hier erstellst, änderst oder löschst, ändern sich auch in Executor, damit alle Agents sie sehen. Eingebaute Mini-Apps bleiben lokal.")
        }
        if !executor.syncState.conflicts.isEmpty {
            Section {
                ForEach(executor.syncState.conflicts, id: \.self) { id in
                    ConflictRow(id: id, executor: executor)
                }
            } header: {
                Text("Konflikte")
            } footer: {
                Text("Diese Mini-Apps wurden auf dem iPhone und in Executor geändert. Orbit behält vorerst die Version auf dem iPhone.")
            }
        }
        Section("Aufgaben") {
            ForEach(executor.tasks) { task in
                T3TaskRow(task: task)
                    .swipeActions {
                        Button("Entfernen", role: .destructive) { executor.removeTask(task) }
                    }
            }
            if executor.tasks.isEmpty {
                Text("Noch keine Aufgaben. Sende eine aus „Neue Mini-App“ oder dem Menü einer Mini-App an T3 Code.")
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            Button("Trennen", role: .destructive) { confirmDisconnect = true }
        }
    }

    static func summary(of report: MiniAppSyncReport) -> String {
        var parts: [String] = []
        if !report.written.isEmpty { parts.append("\(report.written.count) aktualisiert") }
        if !report.deleted.isEmpty { parts.append("\(report.deleted.count) gelöscht") }
        if !report.published.isEmpty { parts.append("\(report.published.count) in Executor gespeichert") }
        parts += report.conflicts.map { "„\($0.id)“: Konflikt, \($0.reason)" }
        parts += report.failed.map { "„\($0.id)“ nicht übernommen, nächster Versuch beim nächsten Sync: \($0.reason)" }
        parts += report.skipped.map { "„\($0.id)“ übersprungen: \($0.reason)" }
        return parts.isEmpty ? "Alles aktuell." : parts.joined(separator: "\n")
    }

    private func signIn() {
        signingIn = true
        Task {
            await executor.signIn { url in
                do {
                    return try await webAuthenticationSession.authenticate(
                        using: url, callback: .customScheme(ExecutorConfig.callbackScheme), additionalHeaderFields: [:])
                } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                    throw ExecutorError.signInCancelled
                }
            }
            signingIn = false
        }
    }
}

private struct ConflictRow: View {
    let id: String
    let executor: ExecutorService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(id)
                .font(.subheadline.weight(.semibold))
            Text("Konflikt · lokal behalten")
                .font(.footnote)
                .foregroundStyle(.orange)
            HStack {
                Button("Executor-Version übernehmen") { Task { await executor.resolveConflict(id: id, keepPhone: false) } }
                Spacer()
                Button("Lokal behalten") { Task { await executor.resolveConflict(id: id, keepPhone: true) } }
            }
            .buttonStyle(.borderless)
            .font(.footnote)
        }
    }
}

private struct T3TaskRow: View {
    let task: T3Task
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            HStack {
                Text(task.statusTitle)
                    .foregroundStyle(task.status == "failed" ? Color.red : task.isActive ? Color.orange : Color.green)
                Text(task.createdAt, format: .relative(presentation: .named))
                    .foregroundStyle(.secondary)
                Spacer()
                if let link = task.link {
                    Button("Öffnen") { openURL(link) }
                        .buttonStyle(.borderless)
                }
            }
            .font(.footnote)
        }
    }
}

/// "An T3 Code senden": starts a thread in the Orbit project with the prompt template.
struct T3TaskSheet: View {
    let executor: ExecutorService
    let miniApp: MiniAppManifest?
    /// Called after the sheet closes with a launched task.
    var launched: () -> Void = {}
    @State var instruction: String
    @State private var sending = false
    @State private var task: T3Task?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Zum Beispiel: Eine Mini-App, die meine Wasser-Gläser zählt", text: $instruction, axis: .vertical)
                        .lineLimit(4...10)
                        .disabled(task != nil)
                } header: {
                    Text(miniApp.map { "Änderung an „\($0.name)“" } ?? "Aufgabe")
                } footer: {
                    Text("T3 Code startet einen Thread im Projekt Orbit. Der Agent veröffentlicht die Mini-App über Executor; nur wenn nativer Code nötig ist, öffnet er einen PR in hrudek/orbit. Neue Mini-Apps erscheinen nach dem nächsten Synchronisieren.")
                }
                if sending {
                    ProgressView()
                }
                if let task {
                    Section("Gestartet") {
                        LabeledContent(task.title, value: task.statusTitle)
                        if let link = task.link {
                            Button("In T3 Code öffnen", systemImage: "arrow.up.forward.app") { openURL(link) }
                        }
                    }
                }
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("An T3 Code senden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(task == nil ? "Abbrechen" : "Fertig") {
                        dismiss()
                        if task != nil { launched() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if task == nil {
                        Button("Senden", action: send)
                            .disabled(sending || instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .interactiveDismissDisabled(sending)
        // The app's alert cannot show over this sheet.
        .modifier(ExecutorApprovalAlert(executor: executor))
    }

    private func send() {
        sending = true
        failure = nil
        Task {
            do {
                task = try await executor.sendTask(instruction.trimmingCharacters(in: .whitespacesAndNewlines), miniApp: miniApp)
            } catch {
                failure = ExecutorService.message(for: error)
            }
            sending = false
        }
    }
}

/// Shows a paused Executor call and answers it. Browser approval takes two steps: open the page, then
/// continue only after the owner says they approved there.
struct ExecutorApprovalAlert: ViewModifier {
    let executor: ExecutorService
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .alert("Freigabe in Executor", isPresented: Binding {
                executor.pendingApproval != nil && !executor.approvalOpenedInBrowser
            } set: { shown in
                if !shown, executor.pendingApproval != nil, !executor.approvalOpenedInBrowser { executor.answer(.cancel) }
            }, presenting: executor.pendingApproval) { approval in
                Button("Erlauben") { executor.answer(.accept) }
                if let url = approval.approvalURL {
                    Button("Im Browser freigeben") {
                        executor.openedApprovalInBrowser()
                        openURL(url)
                    }
                }
                Button("Ablehnen", role: .cancel) { executor.answer(.decline) }
            } message: { approval in
                Text(approval.message)
            }
            .background {
                Color.clear.alert("Im Browser freigegeben?", isPresented: Binding {
                    executor.pendingApproval != nil && executor.approvalOpenedInBrowser
                } set: { shown in
                    if !shown, executor.pendingApproval != nil, executor.approvalOpenedInBrowser { executor.answer(.cancel) }
                }) {
                    Button("Freigegeben, fortsetzen") { executor.answer(.accept) }
                    Button("Abbrechen", role: .cancel) { executor.answer(.cancel) }
                } message: {
                    Text("Bestätige die Anfrage in Executor im Browser und tippe dann auf „Freigegeben, fortsetzen“.")
                }
            }
    }
}
