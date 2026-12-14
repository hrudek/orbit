import SwiftUI
import UIKit
import UniformTypeIdentifiers
import FoundationModels

struct LogsScreen: View {
    let model: OrbitModel
    let logs: LogsModel
    /// Home in the Duo's system bar, as in the chat and builder sheets.
    let home: () -> Void
    @State private var filter = LogFilter()
    @State private var selection = Set<OrbitLogEntry.ID>()
    @State private var editMode = EditMode.inactive
    @State private var importing = false
    @State private var shared: SharedFile?
    @State private var t3Export: PendingExport?
    @State private var analysisExport: PendingExport?
    @State private var clipboardHandoff: ClipboardHandoff?
    @State private var confirmClear = false
    @State private var toast: LogToast?
    @State private var openFailure: OpenFailure?
    @State private var exportFailure: ExportFailure?
    @Environment(\.openURL) private var openURL
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    private let keyboard = KeyboardState.shared

    private var filtered: [OrbitLogEntry] { filter.apply(to: logs.entries, now: .now) }

    private var chosen: [OrbitLogEntry] {
        editMode.isEditing ? filtered.filter { selection.contains($0.id) } : filtered
    }

    private var chosenTitle: String {
        editMode.isEditing ? "\(chosen.count) selected entries" : "All \(chosen.count) shown entries"
    }

    var body: some View {
        NavigationStack {
            List(selection: $selection) {
                Section {
                    if filtered.isEmpty && !logs.imports.isEmpty {
                        emptyState
                    }
                    ForEach(filtered) { entry in
                        NavigationLink {
                            LogDetailView(entry: entry, imported: logs.importedLog(named: entry.origin))
                        } label: {
                            LogRow(entry: entry)
                        }
                    }
                } header: {
                    Text(editMode.isEditing ? "\(chosen.count) selected" : "\(filtered.count) of \(logs.entries.count) entries")
                } footer: {
                    if !filter.isDefault { Text("Filter: \(filter.summary)") }
                }
                if !logs.imports.isEmpty {
                    Section("Imported files") {
                        ForEach(logs.imports) { item in
                            NavigationLink {
                                ImportedLogView(item: item)
                            } label: {
                                Label {
                                    VStack(alignment: .leading) {
                                        Text(item.name).lineLimit(1)
                                        Text(item.importedAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: item.kind.symbol)
                                }
                            }
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { Task { await logs.remove(item) } }
                            }
                        }
                    }
                }
            }
            .overlay {
                if filtered.isEmpty && logs.imports.isEmpty {
                    emptyState
                }
            }
            .logToast($toast)
            .searchable(text: $filter.text, prompt: "Search messages, categories, files")
            .environment(\.editMode, $editMode)
            .navigationTitle("Logs")
            .toolbar { toolbar }
            .refreshable { await logs.reload() }
            .task { await logs.reload() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result {
                    Task { await logs.importFiles(urls) }
                }
            }
            .sheet(item: $shared) { file in
                ShareSheet(url: file.url)
            }
            .sheet(item: $t3Export) { pending in
                LogsT3Sheet(executor: model.executor, export: pending.export)
            }
            .sheet(item: $analysisExport) { pending in
                LogAnalysisSheet(model: model, export: pending.export)
            }
            .alert("Logs copied", isPresented: Binding { clipboardHandoff != nil } set: { if !$0 { clipboardHandoff = nil } },
                   presenting: clipboardHandoff) { handoff in
                Button("Open \(handoff.app.title)") {
                    open(handoff.url, in: handoff.app, logs: nil)
                }
                Button("Cancel", role: .cancel) {}
            } message: { handoff in
                Text("The logs are too long for a link to \(handoff.app.title). They are on the clipboard: paste them into the new chat.")
            }
            .alert("Import failed", isPresented: Binding { logs.failure != nil } set: { if !$0 { logs.dismissFailure() } }) {
                Button("OK") {}
            } message: {
                Text(logs.failure ?? "")
            }
            .alert("Couldn’t open \(openFailure?.app.title ?? "the app")",
                   isPresented: Binding { openFailure != nil } set: { if !$0 { openFailure = nil } },
                   presenting: openFailure) { failure in
                Button("Retry") { open(failure.url, in: failure.app, logs: failure.logs) }
                if let logs = failure.logs {
                    Button("Copy logs") {
                        UIPasteboard.general.string = logs
                        toast = LogToast("Logs copied")
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { failure in
                Text(failure.logs == nil
                     ? "The logs are still on the clipboard."
                     : "Retry, or copy the logs and paste them into \(failure.app.title) yourself.")
            }
            .alert("Couldn’t export the logs", isPresented: Binding { exportFailure != nil } set: { if !$0 { exportFailure = nil } },
                   presenting: exportFailure) { failure in
                Button("Retry") { share(failure.format) }
                Button("Copy as text") { copy() }
                Button("Cancel", role: .cancel) {}
            } message: { failure in
                Text(failure.message)
            }
            .confirmationDialog("Clear the Orbit log?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { Task { await logs.clearBuffer() } }
            } message: {
                Text("Removes what the app and widgets wrote. Imported files and MetricKit reports stay.")
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if logs.isLoading {
            ProgressView("Loading logs…")
                .frame(maxWidth: .infinity)
        } else if logs.entries.isEmpty {
            ContentUnavailableView("No logs yet", systemImage: "doc.text.magnifyingglass",
                                   description: Text("Orbit and its widgets write here. Import .ips reports or a sysdiagnose with the menu."))
        } else if !filter.text.isEmpty {
            ContentUnavailableView.search(text: filter.text)
        } else {
            ContentUnavailableView {
                Label("No entries match these filters", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(filter.summary)
            } actions: {
                Button("Reset filters") { filter = LogFilter() }
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if editMode.isEditing {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") {
                    editMode = .inactive
                    selection = []
                }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            filterMenu
            shareMenu
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Import files…", systemImage: "square.and.arrow.down") { importing = true }
                Button(editMode.isEditing ? "Done selecting" : "Select entries", systemImage: "checkmark.circle") {
                    editMode = editMode.isEditing ? .inactive : .active
                    if !editMode.isEditing { selection = [] }
                }
                Button("Reload", systemImage: "arrow.clockwise") { Task { await logs.reload() } }
                Button("Clear Orbit log", systemImage: "trash", role: .destructive) { confirmClear = true }
            }
        }
        if hasSystemColumn {
            SheetHomeItems(home: home, keyboardVisible: keyboard.isVisible)
        }
    }

    private var filterMenu: some View {
        Menu("Filter", systemImage: filter.isDefault ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") {
            Picker("Minimum level", systemImage: "dial.low", selection: $filter.minimumLevel) {
                ForEach(OrbitLogLevel.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.menu)
            Picker("Time", systemImage: "clock", selection: $filter.timeRange) {
                ForEach(LogTimeRange.allCases) { Text($0.title) }
            }
            .pickerStyle(.menu)
            Section("Sources") {
                ForEach(OrbitLogSource.allCases, id: \.self) { source in
                    Toggle(source.title, isOn: Binding {
                        filter.sources.contains(source)
                    } set: { on in
                        if on { filter.sources.insert(source) } else { filter.sources.remove(source) }
                    })
                }
            }
            Button("Reset filters", systemImage: "arrow.uturn.backward") { filter = LogFilter() }
                .disabled(filter.isDefault)
        }
    }

    private var shareMenu: some View {
        Menu("Share", systemImage: "square.and.arrow.up") {
            Section(chosenTitle) {
                Button("Copy", systemImage: "doc.on.doc", action: copy)
                ForEach(LogExportFormat.allCases) { format in
                    Button("Export as \(format.title)", systemImage: "doc") { share(format) }
                }
            }
            Section("Send to AI") {
                Button("T3 Code", systemImage: "terminal") { t3Export = PendingExport(export: export()) }
                ForEach(LogHandoff.ChatApp.allCases) { app in
                    Button(app.title, systemImage: "bubble.left.and.text.bubble.right") { send(to: app) }
                }
                Button("Other apps (OpenCode, Codex…)", systemImage: "square.and.arrow.up.on.square") {
                    UIPasteboard.general.string = export().render(.text, maxBytes: LogHandoff.clipboardLimit).text
                    share(.text)
                }
                Button("Summarize in Orbit", systemImage: "sparkles") { analysisExport = PendingExport(export: export()) }
            }
        }
        .disabled(chosen.isEmpty)
    }

    private func export() -> LogExport {
        LogExport(entries: chosen, device: logs.deviceInfo,
                  filterSummary: editMode.isEditing ? "\(chosen.count) selected entries" : filter.summary, exportedAt: .now)
    }

    private func copy() {
        let rendered = export().render(.text, maxBytes: LogHandoff.clipboardLimit)
        UIPasteboard.general.string = rendered.text
        toast = LogToast(rendered.included == 1 ? "Copied 1 entry" : "Copied \(rendered.included) entries")
    }

    private func open(_ url: URL, in app: LogHandoff.ChatApp, logs: String?) {
        openURL(url) { accepted in
            if !accepted { openFailure = OpenFailure(app: app, url: url, logs: logs) }
        }
    }

    private func share(_ format: LogExportFormat) {
        let export = export()
        let url = FileManager.default.temporaryDirectory.appending(path: export.fileName(format))
        do {
            try export.render(format).data.write(to: url, options: .atomic)
            shared = SharedFile(url: url)
        } catch {
            OrbitLog(source: .app, category: "logs").error("Writing the export failed: \(error.localizedDescription)")
            exportFailure = ExportFailure(format: format, message: error.localizedDescription)
        }
    }

    private func send(to app: LogHandoff.ChatApp) {
        let text = export().render(.text, maxBytes: LogHandoff.clipboardLimit).text
        switch LogHandoff.action(for: app, logs: text) {
        case .open(let url):
            open(url, in: app, logs: text)
        case .copyAndOpen(let prompt, let url):
            UIPasteboard.general.string = prompt
            clipboardHandoff = ClipboardHandoff(app: app, url: url)
        }
    }
}

private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct PendingExport: Identifiable {
    let id = UUID()
    let export: LogExport
}

private struct OpenFailure {
    let app: LogHandoff.ChatApp
    let url: URL
    /// The logs to offer for copying; nil when they are already on the clipboard.
    let logs: String?
}

/// A short note at the bottom of a log screen. Each has its own id, so a newer one restarts the timer.
private struct LogToast: Equatable {
    let id = UUID()
    let message: String

    init(_ message: String) { self.message = message }
}

private struct LogToastOverlay: ViewModifier {
    @Binding var toast: LogToast?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast {
                    OrbitIsland(text: toast.message) { EmptyView() }
                        .allowsHitTesting(false)
                        .padding(.bottom, OrbitSpacing.m)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: OrbitMotion.reduced), value: toast)
            .task(id: toast?.id) {
                guard let toast else { return }
                AccessibilityNotification.Announcement(toast.message).post()
                try? await Task.sleep(for: .seconds(voiceOver ? OrbitMotion.toastAccessible : OrbitMotion.toast))
                if !Task.isCancelled { self.toast = nil }
            }
    }
}

private extension View {
    func logToast(_ toast: Binding<LogToast?>) -> some View {
        modifier(LogToastOverlay(toast: toast))
    }
}

private struct ExportFailure {
    let format: LogExportFormat
    let message: String
}

private struct ClipboardHandoff {
    let app: LogHandoff.ChatApp
    let url: URL
}

private extension ImportedLog.Kind {
    var symbol: String {
        switch self {
        case .report: "exclamationmark.octagon"
        case .sysdiagnose: "archivebox"
        case .text: "doc.text"
        }
    }
}

private extension OrbitLogLevel {
    var symbol: String {
        switch self {
        case .debug: "ant"
        case .info: "info.circle"
        case .notice: "bell"
        case .error: "exclamationmark.triangle.fill"
        case .fault: "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .debug: .secondary
        case .info: .blue
        case .notice: .teal
        case .error: .orange
        case .fault: .red
        }
    }
}

struct LogRow: View {
    let entry: OrbitLogEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: entry.level.symbol)
                .foregroundStyle(entry.level.color)
                .accessibilityLabel(entry.level.title)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.message)
                    .font(.subheadline)
                    .lineLimit(3)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: OrbitSpacing.xxs) {
                        time
                        Text("·")
                        origin
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        time
                        origin
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.level.title), \(entry.message)")
        .accessibilityValue("\(entry.date.formatted(date: .abbreviated, time: .standard)), \(entry.source.title), \(entry.category)")
    }

    private var time: some View {
        Text(entry.date, format: .dateTime.day().month(.abbreviated).hour().minute().second())
            .monospacedDigit()
    }

    private var origin: some View {
        Text("\(entry.source.title) · \(entry.category)")
    }
}

struct LogDetailView: View {
    let entry: OrbitLogEntry
    let imported: ImportedLog?
    @State private var toast: LogToast?

    var body: some View {
        Form {
            Section {
                Text(entry.message)
                    .textSelection(.enabled)
            }
            Section {
                LabeledContent("Time", value: entry.date.formatted(date: .abbreviated, time: .standard))
                LabeledContent("Level") {
                    Label(entry.level.title, systemImage: entry.level.symbol).foregroundStyle(entry.level.color)
                }
                LabeledContent("Source", value: entry.source.title)
                LabeledContent("Subsystem", value: entry.subsystem)
                LabeledContent("Category", value: entry.category)
                if let origin = entry.origin { LabeledContent("File", value: origin) }
            }
            if let imported, imported.kind == .sysdiagnose {
                NavigationLink("Browse the archive") { ImportedLogView(item: imported) }
            }
            if let detail = entry.detail {
                Section("Details") {
                    Text(detail)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(entry.level.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = LogExport.line(for: entry)
                toast = LogToast("Entry copied")
            }
        }
        .logToast($toast)
    }
}

/// An imported file: the summary of an `.ips` report, the listing and text logs of a sysdiagnose,
/// or the start of a text log.
struct ImportedLogView: View {
    let item: ImportedLog
    @State private var content: Content?

    private enum Content {
        case text(String, truncated: Bool)
        case archive(SysdiagnoseArchive)
        case failure(String)
    }

    var body: some View {
        Group {
            switch content {
            case nil:
                ProgressView()
            case .text(let text, let truncated):
                TextFileView(title: item.name, text: text, truncated: truncated)
            case .failure(let message):
                ContentUnavailableView("Cannot read \(item.name)", systemImage: "exclamationmark.triangle", description: Text(message))
            case .archive(let archive):
                List {
                    Section {
                        ForEach(archive.texts) { file in
                            NavigationLink {
                                TextFileView(title: file.path, text: file.text, truncated: file.truncated)
                            } label: {
                                MemberRow(path: file.path, size: file.size)
                            }
                        }
                    } header: {
                        Text("Text logs")
                    } footer: {
                        Text("The start of up to \(TarScanner.Limits().maxTextFiles) text files. The unified log (system_logs.logarchive) is binary: open it with Console or `log show` on a Mac.")
                    }
                    Section {
                        ForEach(archive.members, id: \.path) { MemberRow(path: $0.path, size: $0.size) }
                    } header: {
                        Text("All files (\(archive.memberCount))")
                    } footer: {
                        if archive.memberCount > archive.members.count {
                            Text("Showing the first \(archive.members.count).")
                        }
                    }
                }
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { content = await load() }
    }

    private func load() async -> Content {
        let item = item
        return await Task.detached(priority: .userInitiated) { () -> Content in
            do {
                switch item.kind {
                case .report:
                    return .text(try IPSReport(url: item.url).summary, truncated: false)
                case .sysdiagnose:
                    return .archive(try SysdiagnoseArchive.read(url: item.url))
                case .text:
                    let prefix = try TextPrefix.read(item.url, limit: LogsModel.textImportLimit)
                    return .text(prefix.text, truncated: prefix.truncated)
                }
            } catch {
                return .failure(error.localizedDescription)
            }
        }.value
    }
}

private struct MemberRow: View {
    let path: String
    let size: Int

    var body: some View {
        LabeledContent {
            Text(Int64(size), format: .byteCount(style: .file))
        } label: {
            Text(path)
                .font(.footnote.monospaced())
                .lineLimit(2)
                .truncationMode(.head)
        }
    }
}

struct TextFileView: View {
    let title: String
    let text: String
    let truncated: Bool
    @State private var toast: LogToast?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if truncated {
                    Label("Only the start of this file is shown.", systemImage: "scissors")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text(text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle((title as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(truncated ? "Copy visible text" : "Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = text
                toast = LogToast(truncated ? "Visible text copied" : "Text copied")
            }
        }
        .logToast($toast)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct LogsT3Sheet: View {
    let executor: ExecutorService
    let export: LogExport
    @State private var sending = false
    @State private var task: T3Task?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var rendered: LogExport.Rendered { export.render(.text, maxBytes: LogHandoff.t3Limit) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Entries", value: rendered.included.formatted())
                    if rendered.omitted > 0 {
                        Text("\(rendered.omitted.formatted()) older entries are left out to keep the prompt small. The prompt says so.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("T3 Code starts a thread in the Orbit project with these logs and asks the agent to find errors and likely causes.")
                }
                if !executor.isConnected {
                    Label("Connect Executor under Settings › Executor first.", systemImage: "link")
                        .foregroundStyle(.orange)
                }
                if sending {
                    HStack(spacing: OrbitSpacing.xs) {
                        ProgressView()
                        Text("Sending to T3 Code…")
                            .foregroundStyle(.secondary)
                    }
                }
                if let task {
                    Section("Started") {
                        LabeledContent(task.title, value: task.statusTitle)
                        if let link = task.link {
                            Button("Open in T3 Code", systemImage: "arrow.up.forward.app") { openURL(link) }
                        }
                    }
                }
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
            .navigationTitle("Send to T3 Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(task == nil ? "Cancel" : "Done") { dismiss() }
                        .disabled(sending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if task == nil {
                        Button("Send", action: send).disabled(sending || !executor.isConnected)
                    }
                }
            }
        }
        .interactiveDismissDisabled(sending)
        .modifier(ExecutorApprovalAlert(executor: executor))
    }

    private func send() {
        sending = true
        failure = nil
        let rendered = rendered
        Task {
            defer { sending = false }
            do {
                task = try await executor.launchThread(title: LogHandoff.t3Title(entryCount: rendered.included),
                                                       message: LogHandoff.prompt(logs: rendered.text))
            } catch {
                failure = ExecutorService.message(for: error)
            }
        }
    }
}

struct LogAnalysisSheet: View {
    let model: OrbitModel
    let export: LogExport
    @State private var engine: Engine?
    @State private var running = false
    @State private var summary: String?
    @State private var summaryEngine: Engine?
    @State private var failure: String?
    @State private var fit: (engine: Engine, included: Int)?
    @State private var toast: LogToast?
    @Environment(\.dismiss) private var dismiss

    /// The Apple Intelligence provider only drafts manifests, so the summary runs its own on-device session.
    enum Engine: Hashable {
        case cloud(AIProviderKind)
        case onDevice
    }

    private static let cloudKinds = AIProviderKind.allCases.filter { $0 != .appleIntelligence }

    private var defaultEngine: Engine {
        let preferred = model.aiSettings.provider
        if preferred == .appleIntelligence, onDeviceAvailable { return .onDevice }
        return .cloud(Self.cloudKinds.contains(preferred) ? preferred : Self.cloudKinds[0])
    }

    /// The on-device model has a small context window.
    private static let onDeviceLimit = 12_000

    private var onDeviceAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Model", selection: Binding { engine ?? defaultEngine } set: { engine = $0 }) {
                        ForEach(Self.cloudKinds) { Text($0.title).tag(Engine.cloud($0)) }
                        if onDeviceAvailable { Text("On device").tag(Engine.onDevice) }
                    }
                    .disabled(running)
                    if let included {
                        LabeledContent("Entries", value: included.formatted())
                        if included == 0 {
                            Text("The newest entry alone is larger than this model accepts. Choose another model.")
                                .foregroundStyle(.orange)
                        } else if export.entries.count > included {
                            Text("\((export.entries.count - included).formatted()) older entries are left out to fit the model.")
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    switch engine ?? defaultEngine {
                    case .cloud(.chatgpt):
                        Text("Sends the logs to ChatGPT with your sign-in (Settings › AI providers).")
                    case .cloud(let kind):
                        Text("Sends the logs to \(kind.title) with your API key (Settings › AI providers).")
                    case .onDevice:
                        Text("Apple Intelligence runs on this iPhone; only the newest logs fit.")
                    }
                }
                if running { ProgressView("Reading the logs…") }
                if let summary {
                    Section(summaryIsCurrent ? "Summary" : "Previous summary") {
                        Text(summary).textSelection(.enabled)
                        Button("Copy", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = summary
                            toast = LogToast("Summary copied")
                        }
                    }
                }
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
            .navigationTitle("Summarize logs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(summary == nil ? "Summarize" : "Again", action: run)
                        .disabled(running || included == nil || included == 0)
                }
            }
            .logToast($toast)
        }
        .interactiveDismissDisabled(running)
        .task(id: engine ?? defaultEngine) {
            let engine = engine ?? defaultEngine
            fit = (engine, export.render(.text, maxBytes: Self.limit(for: engine)).included)
        }
    }

    /// How many entries fit the chosen model; nil until counted for it.
    private var included: Int? {
        guard let fit, fit.engine == engine ?? defaultEngine else { return nil }
        return fit.included
    }

    private var summaryIsCurrent: Bool {
        !running && failure == nil && summaryEngine == engine ?? defaultEngine
    }

    private static func limit(for engine: Engine) -> Int {
        switch engine {
        case .cloud: LogHandoff.analysisLimit
        case .onDevice: onDeviceLimit
        }
    }

    private func run() {
        running = true
        failure = nil
        let engine = engine ?? defaultEngine
        Task {
            defer { running = false }
            do {
                summary = try await analyze(with: engine)
                summaryEngine = engine
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func analyze(with engine: Engine) async throws -> String {
        switch engine {
        case .cloud(let kind):
            let provider = try model.makeProvider(kind)
            let logs = export.render(.text, maxBytes: Self.limit(for: engine)).text
            return LogAnalysis.summary(from: try await provider.reply(to: LogAnalysis.conversation(logs: logs)))
        case .onDevice:
            let logs = export.render(.text, maxBytes: Self.limit(for: engine)).text
            let session = LanguageModelSession(instructions: LogAnalysis.system)
            let response = try await session.respond(to: LogHandoff.prompt(logs: logs))
            return LogAnalysis.summary(from: AIReply(text: response.content))
        }
    }
}
