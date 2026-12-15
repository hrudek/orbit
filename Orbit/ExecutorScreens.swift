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
        OrbitList {
            Section {
                LabeledContent("Status") {
                    Text(statusText)
                        .foregroundStyle(executor.needsSignIn ? Color.orange : executor.isConnected ? Color.green : Color.secondary)
                }
                if let organization = executor.account?.organization {
                    LabeledContent("Organization", value: organization)
                }
                if let approvals = executor.account?.approvalTitle {
                    LabeledContent("Approvals", value: approvals)
                }
                if let error = executor.lastError, error != executor.detectionFailure {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("Orbit gets your apps from Executor (from its Orbit app) and starts tasks in T3 Code. The sign-in stays in this iPhone’s keychain.")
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
        .confirmationDialog("Disconnect from Executor?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { Task { await executor.disconnect() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Synced apps stay on this iPhone.")
        }
    }

    @ViewBuilder private var detectedSection: some View {
        let discovery = executor.discovery
        Section {
            LabeledContent("Organization", value: discovery.organizationSlug ?? "–")
            if discovery.t3Accounts.count > 1 {
                Picker("T3 Code account", selection: Binding(
                    get: { discovery.t3AccountID ?? "" },
                    set: { id in Task { await executor.selectT3Account(id) } })) {
                    ForEach(discovery.t3Accounts) { Text($0.label).tag($0.id) }
                }
                .disabled(executor.isDetecting)
            } else {
                LabeledContent("T3 Code account") {
                    if let account = discovery.t3Account {
                        Text(account.label)
                    } else if executor.isDetecting {
                        Self.checking("Checking accounts…")
                    } else {
                        Text(executor.accountsChecked && executor.detectionFailure == nil ? "None" : "Not checked")
                    }
                }
            }
            if discovery.t3AccountID != nil {
                LabeledContent("Project for Orbit") {
                    if discovery.projectsChecked {
                        Text(discovery.orbitProjectTitle ?? "No project")
                    } else if executor.isDetecting {
                        Self.checking("Finding project…")
                    } else {
                        Text("–")
                    }
                }
            }
            if let failure = executor.detectionFailure, !executor.isDetecting {
                Label("Couldn’t check for a T3 Code account. \(failure)", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.secondary)
            }
            Button(executor.detectionFailure == nil ? "Re-detect" : "Retry", systemImage: "arrow.clockwise") {
                Task { await executor.redetect() }
            }
            .disabled(executor.isDetecting)
        } header: {
            Text("Detected")
        } footer: {
            if discovery.t3AccountID != nil {
                Text("Orbit reads these from Executor and T3 Code. Changes to Orbit go to the T3 Code project with the repository \(ExecutorConfig.repository ?? "–") or named “Orbit”.")
            } else if executor.accountsChecked && executor.detectionFailure == nil {
                Text("No T3 Code account found. Without one, tasks and builds in T3 Code stay off.")
            }
        }
    }

    private static func checking(_ text: String) -> some View {
        HStack(spacing: OrbitSpacing.xs) {
            ProgressView()
            Text(text)
        }
        .foregroundStyle(.secondary)
    }

    private var statusText: String {
        if executor.needsSignIn { return "Not connected – sign in again" }
        return switch executor.connection {
        case .disconnected: "Not connected"
        case .oauth: "Connected"
        case .personalToken: "Connected (personal token)"
        }
    }

    @ViewBuilder private var signInSections: some View {
        Section {
            Button("Connect Executor", systemImage: "person.badge.key", action: signIn)
                .disabled(signingIn)
            if signingIn { Self.checking("Waiting for sign-in…") }
        } footer: {
            Text("When signing in, allow every app, so chat and web apps can use all your Executor apps (Gmail, Home Assistant, …).")
        }
        Section {
            SecureField("Paste token", text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save token") {
                let value = APIKeyMask.normalized(token)
                token = ""
                Task { await executor.usePersonalToken(value) }
            }
            .disabled(APIKeyMask.normalized(token).isEmpty)
        } header: {
            Text("Personal token")
        } footer: {
            Text("A fallback if sign-in doesn’t work: Executor › Account settings › Tokens. A personal token has every right of your account and can’t be limited to Orbit and T3 Code.")
        }
    }

    @ViewBuilder private var connectedSections: some View {
        Section {
            Button("Sync now", systemImage: "arrow.triangle.2.circlepath") {
                Task { await executor.sync() }
            }
            .disabled(executor.isSyncing)
            LabeledContent("Last sync") {
                if executor.isSyncing {
                    Self.checking("Syncing…")
                } else if let lastSync = executor.lastSync {
                    Text(lastSync, format: .dateTime.day().month().hour().minute())
                } else {
                    Text("Never")
                }
            }
            if let report = executor.lastReport {
                let issues = issueLines(in: report)
                if issues.isEmpty {
                    Text(Self.summary(of: report))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    DisclosureGroup {
                        ForEach(issues, id: \.self) { Text($0) }
                            .font(.footnote)
                    } label: {
                        Text(issues.count == 1 ? "1 issue needs attention" : "\(issues.count) issues need attention")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text("Apps")
        } footer: {
            Text("Orbit syncs when it opens. Every app is an Executor app named “Orbit · …”; apps you create, change or delete here change in Executor.")
        }
        if !executor.drafts.isEmpty {
            Section {
                ForEach(executor.drafts) { draft in
                    DraftRow(draft: draft, executor: executor)
                }
            } header: {
                Text("Not saved yet")
            } footer: {
                Text("Orbit publishes these on the next sync. A draft of an app that changed elsewhere waits for you.")
            }
        }
        detectedSection
        Section("Tasks") {
            ForEach(executor.tasks) { task in
                T3TaskRow(task: task)
                    .swipeActions {
                        Button("Remove from list", systemImage: "minus.circle", role: .destructive) { executor.removeTask(task) }
                    }
            }
            if executor.tasks.isEmpty {
                Text("No tasks yet. Send one from New app or an app’s menu to T3 Code.")
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            Button("Disconnect", role: .destructive) { confirmDisconnect = true }
        }
    }

    /// One line of counts, e.g. "2 updated · 1 saved to Executor".
    static func summary(of report: OrbitSyncReport) -> String {
        var parts: [String] = []
        if !report.installed.isEmpty { parts.append("\(report.installed.count) updated") }
        if !report.removed.isEmpty { parts.append("\(report.removed.count) removed") }
        if !report.published.isEmpty { parts.append("\(report.published.count) saved to Executor") }
        return parts.isEmpty ? "Everything up to date" : parts.joined(separator: " · ")
    }

    /// Failures and skipped packages, one line each.
    private func issueLines(in report: OrbitSyncReport) -> [String] {
        report.failed.map { "“\($0.name)” not updated, retried on the next sync: \($0.reason)" }
            + report.skipped.map { "“\($0.name)” skipped, the last working version stays: \($0.reason)" }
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

private struct DraftRow: View {
    let draft: OrbitPublishOperation
    let executor: ExecutorService
    @State private var working = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            HStack {
                Text(draft.name)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if working {
                    ProgressView()
                } else {
                    OrbitBadge(text: badge, color: .orange)
                }
            }
            if let detail = failure ?? draft.lastError {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack {
                if !otherAccount {
                    Button(executor.isUnbound(draft) ? "Speichern" : "Try again") { retry() }
                        .orbitHitTarget()
                }
                Button(executor.isUnbound(draft) ? "Verwerfen" : "Discard", role: .destructive) { executor.discardDraft(draft.id) }
                    .orbitHitTarget()
            }
            .buttonStyle(.borderless)
            .font(.footnote)
            .disabled(working)
        }
    }

    private var otherAccount: Bool { executor.isFromOtherAccount(draft) }

    private var badge: String {
        if otherAccount { return "Anderes Executor-Konto" }
        if executor.isUnbound(draft) { return "Konto unbekannt – zum Speichern tippen" }
        return switch draft.blocked {
        case .changedElsewhere?: "App wurde woanders geändert"
        case .failed?: "Failed"
        case nil: "Nicht gespeichert – wird erneut versucht"
        }
    }

    private func retry() {
        working = true
        Task {
            do {
                try await executor.retryDraft(draft.id)
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
            working = false
        }
    }
}

/// An app's versions in Executor; tapping one makes it the active version again. Online only.
struct AppVersionsSheet: View {
    let app: MiniAppManifest
    let executor: ExecutorService
    @State private var versions: [ExecutorAppVersion]?
    @State private var failure: String?
    @State private var confirming: ExecutorAppVersion?
    @State private var working = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let failure {
                    Text(failure)
                        .foregroundStyle(.secondary)
                }
                if let versions {
                    ForEach(versions, id: \.id) { version in
                        Button { confirming = version } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(version.createdAt)
                                    Text(version.id)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if version.id == executor.installedVersion(of: app.id) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .disabled(working || version.id == executor.installedVersion(of: app.id))
                    }
                } else if failure == nil {
                    ProgressView()
                }
            }
            .navigationTitle("Versions of \(app.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Use this version?", isPresented: Binding { confirming != nil } set: { if !$0 { confirming = nil } },
                                titleVisibility: .visible, presenting: confirming) { version in
                Button("Use version from \(version.createdAt)") { rollback(to: version) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Executor makes it the active version again; the newer ones stay in the list.")
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard executor.isConnected else {
            failure = "Offline: versions need a connection to Executor."
            return
        }
        do {
            versions = try await executor.versions(of: app.id)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func rollback(to version: ExecutorAppVersion) {
        working = true
        Task {
            do {
                try await executor.rollback(app.id, to: version.id)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
            working = false
        }
    }
}

private struct T3TaskRow: View {
    let task: T3Task
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xxs) {
            Text(task.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            HStack(spacing: OrbitSpacing.xs) {
                OrbitBadge(text: task.statusTitle, color: color)
                Text(task.createdAt, format: .relative(presentation: .named))
                    .foregroundStyle(.secondary)
                Spacer()
                if let link = task.link {
                    Button("Open") { openURL(link) }
                        .buttonStyle(.borderless)
                        .orbitHitTarget()
                        .accessibilityLabel("Open “\(task.title)” in T3 Code")
                }
            }
            .font(.footnote)
        }
    }

    private var color: Color {
        switch task.tone {
        case .active: .blue
        case .waiting: .orange
        case .done: .green
        case .failed: .red
        case .stopped: .secondary
        }
    }
}

/// "Send to T3 Code": starts a thread in the Orbit project with the prompt template.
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
                    TextField("For example: an app that counts my glasses of water", text: $instruction, axis: .vertical)
                        .lineLimit(4...10)
                        .disabled(task != nil || sending)
                } header: {
                    Text(miniApp.map { "Change to “\($0.name)”" } ?? "Task")
                } footer: {
                    Text("T3 Code starts a thread in the Orbit project. The agent publishes the app through Executor; only when native code is needed does it open a PR in \(ExecutorConfig.repository ?? "Orbit"). New apps appear after the next sync.")
                }
                if sending {
                    T3SendingRow()
                }
                if let task {
                    Section("Started") {
                        LabeledContent(task.title, value: task.statusTitle)
                        if let link = task.link {
                            Button("Open in T3 Code", systemImage: "arrow.up.forward.app") { openURL(link) }
                        }
                    }
                    if let notice = executor.scratchNotice {
                        Label(notice, systemImage: "info.circle")
                    }
                }
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Send to T3 Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(task == nil ? "Cancel" : "Done") {
                        dismiss()
                        if task != nil { launched() }
                    }
                    .disabled(sending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if task == nil {
                        Button("Send", action: send)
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
/// continue only after the owner says they approved there. Only the buttons answer: SwiftUI dismisses an
/// alert before its button action runs, so answering in the binding's setter would cancel every choice.
struct ExecutorApprovalAlert: ViewModifier {
    let executor: ExecutorService
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .alert("Approval in Executor", isPresented: Binding {
                executor.pendingApproval != nil && !executor.approvalOpenedInBrowser
            } set: { _ in }, presenting: executor.pendingApproval) { approval in
                Button("Allow") { executor.answer(.accept) }
                if let url = approval.approvalURL {
                    Button("Approve in browser") {
                        executor.openedApprovalInBrowser()
                        openURL(url)
                    }
                }
                Button("Decline", role: .cancel) { executor.answer(.decline) }
            } message: { approval in
                Text(approval.message)
            }
            .background {
                Color.clear.alert("Approved in the browser?", isPresented: Binding {
                    executor.pendingApproval != nil && executor.approvalOpenedInBrowser
                } set: { _ in }) {
                    Button("Approved, continue") { executor.answer(.accept) }
                    Button("Cancel", role: .cancel) { executor.answer(.cancel) }
                } message: {
                    Text("Confirm the request in Executor in the browser, then tap “Approved, continue”.")
                }
            }
    }
}

private struct T3SendingRow: View {
    var body: some View {
        HStack(spacing: OrbitSpacing.xs) {
            ProgressView()
            Text("Sending to T3 Code…")
                .foregroundStyle(.secondary)
        }
    }
}
