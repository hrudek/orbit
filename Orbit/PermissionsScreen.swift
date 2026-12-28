import SwiftUI
import UIKit

struct PermissionsScreen: View {
    let permissions: DataPermissions
    let changed: () async -> Void
    var miniApps: [MiniAppManifest] = []
    var actions: ActionRunner?

    var body: some View {
        OrbitList {
            Section {
                AllowAllButton(permissions: permissions, changed: changed)
                    .controlSize(.large)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } footer: {
                Text(PermissionsText.intro)
            }
            Section("Sources") {
                ForEach(Permission.allCases) { source in
                    PermissionRow(source: source, access: permissions.access[source]) {
                        await permissions.request([source])
                        await changed()
                    }
                }
            }
            if let actions {
                MiniAppGrantsSection(apps: miniApps, runner: actions)
            }
            Section {
                SettingsButton()
            } footer: {
                Text(PermissionsText.settings)
            }
        }
        .task { await permissions.refresh() }
    }
}

struct PermissionsOnboarding: View {
    let permissions: DataPermissions
    let changed: () async -> Void
    let done: () -> Void

    var body: some View {
        OrbitSheet(title: "Data Access", close: done) {
            OrbitList {
                Section {
                    Text("Apps show events, reminders, weather, birthdays, motion and Health data. Orbit needs your permission for each.")
                }
                Section {
                    ForEach(Permission.allCases) { source in
                        OrbitSettingsRow(title: source.title, symbol: source.symbol, detail: source.explanation)
                    }
                } footer: {
                    Text(PermissionsText.intro)
                }
            }
            .safeAreaBar(edge: .bottom) {
                SheetActions {
                    AllowAllButton(permissions: permissions) {
                        await changed()
                        done()
                    }
                } secondary: {
                    Button("Later") { done() }
                }
            }
        }
        .interactiveDismissDisabled(permissions.isRequesting)
    }
}

private enum PermissionsText {
    static let intro = "iOS asks for each source in its own dialog; Orbit cannot grant itself anything. Orbit reads these sources and writes only when an app you allowed runs an action."
    static let settings = "iOS does not ask a second time after you deny access. Change it in Settings › Apps › Orbit; for Health, in the Health app under Profile › Apps › Orbit. Focus status is not available yet."
}

private struct AllowAllButton: View {
    let permissions: DataPermissions
    let changed: () async -> Void

    var body: some View {
        Button {
            Task {
                await permissions.requestAll()
                await changed()
            }
        } label: {
            HStack {
                Label("Allow All", systemImage: "checkmark.shield")
                if permissions.isRequesting {
                    Spacer()
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity)
        }
        .orbitProminent()
        .labelStyle(.titleAndIcon)
        .disabled(permissions.isRequesting)
    }
}

private struct PermissionRow: View {
    let source: Permission
    let access: DataAccess?
    let request: () async -> Void

    var body: some View {
        OrbitSettingsRow(title: source.title, symbol: source.symbol, detail: source.explanation) {
            if let access, access.canRequest {
                Button("Allow") { Task { await request() } }
                    .buttonStyle(.bordered)
            } else {
                StatusDot(access.map { SetupStatus($0.label, $0.tone) } ?? SetupStatus("Checking", .plain))
            }
        }
    }
}

private struct SettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open Settings", systemImage: "gear") {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        }
    }
}

extension DataAccess {
    var tone: OrbitTone {
        switch self {
        case .granted, .requested: .ok
        case .limited, .writeOnly, .notDetermined: .warning
        case .denied, .restricted: .critical
        case .unavailable: .plain
        }
    }
}

extension DataPermissions {
    var status: SetupStatus {
        guard !access.isEmpty else { return SetupStatus("Checking", .plain) }
        let available = Permission.allCases.filter { access[$0] != .unavailable }
        let readable = readable.count
        return readable == available.count
            ? SetupStatus("All allowed", .ok)
            : SetupStatus("\(readable) of \(available.count)", .warning)
    }
}
