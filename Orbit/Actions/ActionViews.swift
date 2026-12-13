import SwiftUI

/// The grant sheet, the confirmation for destructive actions and the result banner of a mini-app screen.
struct MiniAppActionPrompts: ViewModifier {
    @Bindable var runner: ActionRunner

    func body(content: Content) -> some View {
        content
            .sheet(item: $runner.grantRequest) { request in
                ActionGrantSheet(request: request) { allowed in
                    request.reply(allowed)
                    runner.grantRequest = nil
                }
                .presentationDetents([.medium, .large])
            }
            .confirmationDialog(runner.confirmation?.title ?? "", isPresented: Binding {
                runner.confirmation != nil
            } set: { shown in
                if !shown, let confirmation = runner.confirmation {
                    confirmation.reply(false)
                    runner.confirmation = nil
                }
            }, titleVisibility: .visible, presenting: runner.confirmation) { confirmation in
                Button("Continue", role: .destructive) {
                    confirmation.reply(true)
                    runner.confirmation = nil
                }
                Button("Cancel", role: .cancel) {
                    confirmation.reply(false)
                    runner.confirmation = nil
                }
            } message: { confirmation in
                Text(confirmation.message)
            }
            .overlay(alignment: .bottom) {
                if let banner = runner.banner {
                    Label(banner.text, systemImage: banner.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(banner.success ? Color.primary : Color.orange)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: .capsule)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .id(banner.id)
                }
            }
            .animation(.snappy, value: runner.banner)
    }
}

/// "Water wants to: log water to Health …", with Allow and Don't Allow.
struct ActionGrantSheet: View {
    let request: ActionRunner.GrantRequest
    let answer: (Bool) -> Void

    private var categories: [ActionCategory] {
        ActionCategory.allCases.filter { request.actions[$0] != nil }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label {
                        Text("“\(request.app.name)” wants to:")
                            .font(.headline)
                    } icon: {
                        Image(systemName: request.app.symbol)
                            .foregroundStyle(request.app.tintColor)
                    }
                }
                ForEach(categories, id: \.self) { category in
                    let info = ActionCatalog.info(category)
                    Section {
                        ForEach(request.actions[category] ?? []) { action in
                            Label(action.grantText, systemImage: action.destructive ? "trash" : "checkmark")
                                .foregroundStyle(action.destructive ? Color.red : Color.primary)
                        }
                    } header: {
                        Label(info.title, systemImage: info.symbol)
                    } footer: {
                        Text(info.permission)
                    }
                }
                Section {
                    Text("Orbit checks every value before it is saved and asks again before anything is deleted. You can take this back in the mini-app’s More menu or in Settings › Data Access.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Allow Actions")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button { answer(true) } label: {
                        Text("Allow").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    Button("Don’t Allow") { answer(false) }
                }
                .padding()
                .background(.bar)
            }
        }
        .onDisappear { answer(false) }
    }
}

/// The actions a mini-app may run, with Revoke per category: its More menu and Settings › Data Access.
struct MiniAppGrantsList: View {
    let appID: String
    let appName: String
    let runner: ActionRunner

    var body: some View {
        let categories = runner.grantedCategories(for: appID)
        let actions = runner.grantedActions(for: appID)
        if categories.isEmpty {
            Text("\(appName) has not been allowed to do anything yet. It asks the first time it needs to.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        ForEach(categories, id: \.self) { category in
            let info = ActionCatalog.info(category)
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(info.title)
                        Text(actions.filter { $0.category == category }.map(\.grantText).joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: info.symbol)
                }
                Spacer()
                Button("Revoke", role: .destructive) { runner.revoke(category, for: appID) }
                    .buttonStyle(.borderless)
            }
        }
    }
}

struct MiniAppGrantsSheet: View {
    let app: MiniAppManifest
    let runner: ActionRunner
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    MiniAppGrantsList(appID: app.id, appName: app.name, runner: runner)
                } footer: {
                    Text("Revoking stops the mini-app until you allow it again. iOS permissions (Health, Calendar, …) stay as they are in the Settings app.")
                }
                if let state = app.state, !state.isEmpty {
                    Section {
                        Text("Its counters, notes and lists are kept on this iPhone only and are not synced.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Action Permissions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
    }
}

/// Settings › Data Access: every mini-app that holds a grant.
struct MiniAppGrantsSection: View {
    let apps: [MiniAppManifest]
    let runner: ActionRunner

    var body: some View {
        let granted = apps.filter { !runner.grantedCategories(for: $0.id).isEmpty }
        Section {
            if granted.isEmpty {
                Text("No mini-app may write anything yet. Each one asks the first time it needs to.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(granted) { app in
                DisclosureGroup {
                    MiniAppGrantsList(appID: app.id, appName: app.name, runner: runner)
                } label: {
                    Label(app.name, systemImage: app.symbol)
                }
            }
        } header: {
            Text("Mini-app actions")
        } footer: {
            Text("What each mini-app may write or change. Destructive actions always ask again.")
        }
    }
}
