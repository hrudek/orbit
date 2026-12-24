import SwiftUI

struct SettingsScreen: View {
    let model: OrbitModel
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let device = LogsModel.shared.deviceInfo
        List {
            Section { row(.executor) }
            Section {
                row(.permissions)
                row(.health)
                row(.widgets)
                row(.watch)
            }
            Section {
                NavigationLink(value: OrbitPage.logs) { Label("Logs", systemImage: "list.bullet.rectangle") }
            }
            Section {
                LabeledContent("Device", value: device.model)
                LabeledContent("System", value: device.system)
                LabeledContent("Orbit", value: device.appVersion)
            }
            .textSelection(.enabled)
            Section {
                row(.ai)
            } footer: {
                Text("For Build in Orbit and Summarize in Orbit in Logs.")
            }
        }
        .navigationTitle("Settings")
        .toolbar { CloseButton(navigator: navigator) }
    }

    private func row(_ area: SetupArea) -> some View {
        NavigationLink(value: OrbitPage.setup(area)) {
            LabeledContent {
                Text(model.status(of: area).text)
            } label: {
                Label(area.title, systemImage: area.symbol)
            }
        }
    }
}

struct SetupPage: View {
    let area: SetupArea
    let model: OrbitModel

    var body: some View {
        switch area {
        case .health:
            HealthScreen(state: model.health.state, status: model.status(of: .health), recordsRequested: model.health.recordsRequested,
                         requestAccess: { Task { await model.requestHealthAccess() } },
                         requestRecords: { Task { await model.requestHealthRecordAccess() } })
        case .widgets:
            WidgetsScreen(apps: model.miniApps)
        case .watch:
            WatchScreen(state: model.watch.state, status: model.status(of: .watch), leftOut: model.watch.leftOut)
        case .permissions:
            PermissionsScreen(permissions: model.permissions, changed: { await model.dataAccessChanged() },
                              miniApps: model.miniApps, actions: model.actions)
        case .ai:
            AIProvidersScreen(model: model)
        case .executor:
            ExecutorScreen(executor: model.executor)
        }
    }
}

extension OrbitModel {
    func status(of area: SetupArea) -> SetupStatus {
        switch area {
        case .health:
            switch health.state {
            case .unavailable: SetupStatus("Not available", .secondary)
            case .notRequested: SetupStatus("Allow", .orange)
            case .requested: SetupStatus("Requested", .green)
            }
        case .widgets:
            miniApps.contains { !$0.widgets.families.isEmpty }
                ? SetupStatus("Ready", .green)
                : SetupStatus("No widgets", .secondary)
        case .watch:
            switch watch.state {
            case .checking: SetupStatus("Checking", .secondary)
            case .unsupported: SetupStatus("Not available", .secondary)
            case .notPaired: SetupStatus("No watch", .secondary)
            case .appMissing: SetupStatus("Not installed", .orange)
            case .connected: SetupStatus("Connected", .green)
            }
        case .permissions:
            permissions.status
        case .ai:
            switch aiProvider {
            case .appleIntelligence: SetupStatus("Apple Intelligence", .green)
            case .some(let kind): SetupStatus(kind.title, .green)
            case nil: SetupStatus(aiSettings.provider == .appleIntelligence ? "Not available" : "No key", .orange)
            }
        case .executor:
            executor.needsSignIn ? SetupStatus("Sign in again", .orange)
                : !executor.isConnected ? SetupStatus("Not connected", .secondary)
                : executor.lastSync.map { SetupStatus("Synced \($0.formatted(date: .omitted, time: .shortened))", .green) }
                ?? SetupStatus("Connected", .green)
        }
    }
}
