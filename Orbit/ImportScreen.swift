import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension Navigator {
    func importFile(_ file: URL) async {
        await review {
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            return try ManifestImport.read(file)
        }
    }

    func importPasted(_ text: String) async {
        await review { Data(text.utf8) }
    }

    private func review(_ data: @escaping @Sendable () throws -> Data) async {
        let result = await Task.detached { () -> Result<MiniAppManifest, ManifestImportError> in
            do {
                return .success(try ManifestImport.manifest(from: data()))
            } catch let error as ManifestImportError {
                return .failure(error)
            } catch {
                return .failure(ManifestImportError(reason: error.localizedDescription))
            }
        }.value
        switch result {
        case .success(let manifest):
            importError = nil
            imported = manifest
            addPath.append(.importReview)
        case .failure(let error):
            importError = error
            if addPath.last != .importFile { addPath.append(.importFile) }
        }
    }
}

struct ChooseFileButton<Label: View>: View {
    @ViewBuilder let label: Label
    @State private var choosing = false
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Button { choosing = true } label: { label }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { result in
                if case .success(let file) = result { Task { await navigator.importFile(file) } }
            }
    }
}

struct ImportScreen: View {
    @State private var copied = false
    @Environment(Navigator.self) private var navigator

    var body: some View {
        @Bindable var navigator = navigator
        List {
            if let error = navigator.importError { failure(error) }
            Section {
                PasteButton(payloadType: String.self) { texts in
                    guard let text = texts.first else { return }
                    Task { @MainActor in await navigator.importPasted(text) }
                }
                .buttonBorderShape(.capsule)
                ChooseFileButton { Label("Choose File", systemImage: "folder") }
            } footer: {
                Text("One JSON object, as the tool returned it.")
            }
            Section("Or type it") {
                TextField("JSON", text: $navigator.importText, prompt: Text(verbatim: "{ \"formatVersion\": 1, … }"), axis: .vertical)
                    .font(.footnote.monospaced())
                    .lineLimit(4...12)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Review") { Task { await navigator.importPasted(navigator.importText) } }
                    .disabled(navigator.importText.allSatisfy(\.isWhitespace))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Paste JSON")
        .onDisappear { navigator.importError = nil }
    }

    private func failure(_ error: ManifestImportError) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This file can’t be added")
                        .font(.headline)
                    if let path = error.path {
                        Text(path)
                            .font(.footnote.monospaced())
                    }
                    Text(error.reason)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            Button(copied ? "Error Copied" : "Copy Error", systemImage: copied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = error.localizedDescription
                copied = true
            }
            if error.needsExecutor {
                NavigationLink(value: OrbitPage.describe(nil)) {
                    Label("Describe It for a Deployment", systemImage: "text.bubble")
                }
            }
        }
        .onChange(of: error) { copied = false }
    }
}

struct ImportReviewScreen: View {
    let model: OrbitModel
    @State private var phase = Phase.review
    @State private var failure: String?
    @Environment(Navigator.self) private var navigator

    private enum Phase: Equatable {
        case review, working, unsaved
        case added(MiniAppManifest, String)
    }

    var body: some View {
        if case .added(let app, let place) = phase {
            AddedView(app: app, place: place, model: model)
                .navigationBarBackButtonHidden()
        } else if let app = navigator.imported {
            review(app)
        } else {
            ContentUnavailableView("Nothing to review", systemImage: "doc")
        }
    }

    private func review(_ app: MiniAppManifest) -> some View {
        List {
            Section {
                HStack(spacing: OrbitSpacing.s) {
                    LauncherIcon(item: .miniApp(app), size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.headline)
                        Text(app.summary ?? (app.isWidgetOnly ? "Only widgets" : "App"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Kind", value: app.isWidgetOnly ? "Widgets" : app.widgets.families.isEmpty ? "App" : "App with widgets")
                LabeledContent("Reads", value: list(app.permissions.map(\.title)))
                LabeledContent("Can change", value: list(app.actionCategories.map { ActionCatalog.info($0).title }))
            } footer: {
                Text("Only add files from sources you trust.")
            }
            uses("Actions", app.actionUses) { ActionCatalog.spec($0)?.title ?? $0 }
            uses("Opens", app.linkUses) { $0 }
            install(app)
            Section("Preview without data") {
                VStack(alignment: .leading, spacing: OrbitSpacing.l) {
                    if !app.isWidgetOnly {
                        MiniAppView(node: app.layout, context: DataContext(snapshot: DataSnapshot()), tint: app.tintColor)
                            .frame(maxWidth: .infinity)
                    }
                    InertWidgets(app: app)
                }
                .padding(.vertical, OrbitSpacing.xs)
                .disabled(true)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .navigationTitle("Review")
        .alert("Couldn’t add “\(app.name)”", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    @ViewBuilder private func uses(_ header: String, _ uses: [ManifestUse], title: @escaping (String) -> String) -> some View {
        if !uses.isEmpty {
            Section(header) {
                ForEach(uses, id: \.what) { use in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(use.what))
                        Text(use.places.formatted(.list(type: .and)))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private func install(_ app: MiniAppManifest) -> some View {
        let taken = model.miniApps.contains { $0.name.localizedCaseInsensitiveCompare(app.name) == .orderedSame }
        Section {
            if phase == .unsaved {
                Label("Not saved yet", systemImage: "tray.and.arrow.up")
                NavigationLink("Open Draft", value: OrbitPage.setup(.executor))
            } else {
                Button(taken ? "Add Another Copy to This iPhone" : "Add to This iPhone", systemImage: "iphone") { add(app) }
                    .fontWeight(.semibold)
                if model.executor.isConnected {
                    Button(taken ? "Publish Another Copy to Executor" : "Publish to Executor", systemImage: "arrow.up.circle") { publish(app) }
                }
                if phase == .working {
                    HStack(spacing: OrbitSpacing.xs) {
                        ProgressView()
                        Text("Publishing…").foregroundStyle(.secondary)
                    }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: OrbitSpacing.xxs) {
                if phase == .unsaved { Text("Open the draft to see what is missing and to finish publishing.") }
                if taken { Text("You already have an app named “\(app.name)”.") }
                if phase != .unsaved, model.executor.isConnected {
                    Text("Executor: \(model.executor.organization ?? "your organization")")
                }
            }
        }
        .disabled(phase == .working)
    }

    private func list(_ names: [String]) -> String {
        names.isEmpty ? "Nothing" : names.formatted(.list(type: .and))
    }

    private func add(_ app: MiniAppManifest) {
        do {
            finish(try model.installLocal(app), place: "on this iPhone")
        } catch {
            failure = error.localizedDescription
        }
    }

    private func publish(_ app: MiniAppManifest) {
        guard !model.demoMode else { return failure = DemoUnavailable().localizedDescription }
        phase = .working
        let drafts = Set(model.executor.drafts.map(\.id))
        Task {
            do {
                finish(try await model.publish(app, base: nil, baseVersion: nil), place: "in \(model.executor.organization ?? "Executor")")
            } catch {
                if model.executor.drafts.contains(where: { !drafts.contains($0.id) }) {
                    phase = .unsaved
                } else {
                    phase = .review
                    failure = error.localizedDescription
                }
            }
        }
    }

    private func finish(_ app: MiniAppManifest, place: String) {
        phase = .added(app, place)
        navigator.importText = ""
        AccessibilityNotification.Announcement("\(app.name) is \(place)").post()
    }
}

private struct AddedView: View {
    let app: MiniAppManifest
    let place: String
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator

    private var onBoard: Bool { model.board.tiles.contains { $0.appID == app.id } }

    var body: some View {
        ContentUnavailableView {
            VStack(spacing: OrbitSpacing.m) {
                LauncherIcon(item: .miniApp(app), size: 72)
                Text("\(app.name) is \(place)")
                    .font(.title2.bold())
            }
            .padding(.bottom, OrbitSpacing.xs)
        } description: {
            if onBoard { Text("Its widget is on your Board.") }
        } actions: {
            Button(app.isWidgetOnly ? "View Widgets" : "Open") { navigator.open(app) }
                .orbitProminent()
                .controlSize(.large)
            if let family = app.boardFamily(first: model.board.tiles.isEmpty), !onBoard {
                Button("Add to Board") { model.updateBoard { $0.setTile(app.id, family: family) } }
            }
            if !app.permissions.isEmpty {
                NavigationLink("Review Data Access", value: OrbitPage.setup(.permissions))
            }
        }
        .background(Color.orbitCanvas.ignoresSafeArea())
        .toolbar { CloseButton(navigator: navigator) }
    }
}
