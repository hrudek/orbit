import SwiftUI

struct AppInfoScreen: View {
    let id: String
    let model: OrbitModel
    @State private var sheet: InfoSheet?
    @State private var confirmingDelete = false
    @State private var deleting = false
    @State private var failure: String?
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss

    private enum InfoSheet: String, Identifiable {
        case settings, grants, versions, homeScreen

        var id: Self { self }
    }

    var body: some View {
        if let app = model.manifest(id: id) {
            List {
                Section {
                    header(app)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                use(app)
                access(app)
                manage(app)
            }
            .navigationTitle("App Info")
            .toolbarTitleDisplayMode(.inline)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .settings: MiniAppSettingsSheet(app: app, settings: model.settings[id] ?? MiniAppSettings()) { model.saveSettings($0, for: id) }
                case .grants: MiniAppGrantsSheet(app: app, runner: model.actions)
                case .versions: AppVersionsSheet(app: app, executor: model.executor)
                case .homeScreen: HomeScreenSheet(app: app)
                }
            }
            .alert("Couldn’t delete “\(app.name)”", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
                Button("Retry") { delete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
        } else {
            MissingApp()
        }
    }

    private func header(_ app: MiniAppManifest) -> some View {
        VStack(spacing: OrbitSpacing.xs) {
            LauncherIcon(item: .miniApp(app), size: 72)
            Text(app.name)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            if let summary = app.summary {
                Text(summary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Text(origin(app))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func origin(_ app: MiniAppManifest) -> String {
        "\(model.isLocal(id) ? "On this iPhone" : "From Executor") · Version \(app.version)"
    }

    private func use(_ app: MiniAppManifest) -> some View {
        Section {
            if !app.isWidgetOnly {
                Button("Open", systemImage: "arrow.up.forward.app") { navigator.open(app) }
                Toggle(isOn: Binding { model.board.favorites.contains(.miniApp(id)) } set: { on in
                    model.updateBoard { $0.setFavorite(.miniApp(id), on) }
                }) {
                    Label("Favorite", systemImage: "star")
                }
                .tint(.green)
            }
            if !app.boardFamilies.isEmpty {
                Picker(selection: Binding { model.board.tiles.first { $0.appID == id }?.family } set: { family in
                    model.updateBoard { $0.setTile(id, family: family) }
                }) {
                    Text("Off").tag(MiniAppWidgetFamily?.none)
                    ForEach(app.boardFamilies, id: \.self) { Text($0.title).tag(Optional($0)) }
                } label: {
                    Label("On Board", systemImage: "rectangle.3.group")
                }
            }
            if !app.widgets.families.isEmpty {
                NavigationLink(value: OrbitPage.widgets(id)) {
                    LabeledContent {
                        Text("\(app.widgets.families.count)")
                    } label: {
                        Label("Widgets", systemImage: "square.grid.2x2")
                    }
                }
            }
            if !app.isWidgetOnly {
                Button("Add to Home Screen", systemImage: "plus.app") { sheet = .homeScreen }
            }
        }
    }

    @ViewBuilder private func access(_ app: MiniAppManifest) -> some View {
        if app.hasSettings || !app.permissions.isEmpty || !app.actionIDs.isEmpty {
            Section {
                if app.hasSettings {
                    Button("App Settings", systemImage: "gearshape") { sheet = .settings }
                }
                if !app.permissions.isEmpty {
                    NavigationLink(value: OrbitPage.setup(.permissions)) {
                        LabeledContent {
                            Text(app.permissions.map(\.title).formatted(.list(type: .and)))
                        } label: {
                            Label("Data Access", systemImage: "hand.raised")
                        }
                    }
                }
                if !app.actionIDs.isEmpty {
                    Button("Action Permissions", systemImage: "checkmark.shield") { sheet = .grants }
                }
            }
        }
    }

    private func manage(_ app: MiniAppManifest) -> some View {
        Section {
            if !model.isLocal(id) {
                Button("Change App", systemImage: "wand.and.outline") { navigator.add([.describe(id)]) }
                Button("Versions", systemImage: "clock.arrow.circlepath") { sheet = .versions }
                if let slug = model.executor.slug(of: id) {
                    LabeledContent {
                        Text(slug).textSelection(.enabled)
                    } label: {
                        Label("Executor app", systemImage: "shippingbox")
                    }
                }
            }
            Button(role: .destructive) { confirmingDelete = true } label: {
                HStack {
                    Label("Delete", systemImage: "trash")
                    if deleting {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .foregroundStyle(.red)
            .disabled(deleting || !(model.isLocal(id) || model.executor.isConnected))
            .confirmationDialog(deleteTitle(app), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete “\(app.name)”", role: .destructive, action: delete)
            } message: {
                if !model.isLocal(id) { Text("All versions will be lost and its widgets will be empty.") }
            }
        } footer: {
            if !model.isLocal(id), !model.executor.isConnected {
                Text("Deleting needs a connection to Executor.")
            }
        }
    }

    private func deleteTitle(_ app: MiniAppManifest) -> String {
        model.isLocal(id) ? "Delete “\(app.name)” and its data from this iPhone?" : "Delete “\(app.name)” from Executor and this iPhone?"
    }

    private func delete() {
        deleting = true
        Task {
            do {
                try await model.delete(id: id)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
            deleting = false
        }
    }
}

struct MissingApp: View {
    var body: some View {
        ContentUnavailableView("App not available", systemImage: "square.dashed",
                               description: Text("This app is no longer installed in Orbit."))
    }
}
