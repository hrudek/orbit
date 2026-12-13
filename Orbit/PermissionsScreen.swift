import SwiftUI
import UIKit

/// Setup › Data Access: one row per source and "Allow All".
struct PermissionsScreen: View {
    let permissions: DataPermissions
    let changed: () async -> Void
    /// Mini-apps and the runner that holds their action grants, revocable here.
    var miniApps: [MiniAppManifest] = []
    var actions: ActionRunner?

    var body: some View {
        List {
            Section {
                AllowAllButton(permissions: permissions, changed: changed)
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
        .navigationTitle("Data Access")
        .task { await permissions.refresh() }
    }
}

/// Offered once at first launch; "Later" leaves everything as it is.
struct PermissionsOnboarding: View {
    let permissions: DataPermissions
    let changed: () async -> Void
    let done: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Mini-apps show events, reminders, weather, birthdays, motion and Health data. Orbit needs your permission for each.")
                }
                Section {
                    ForEach(Permission.allCases) { source in
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.title)
                                Text(source.explanation)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: source.symbol)
                        }
                    }
                } footer: {
                    Text(PermissionsText.intro)
                }
            }
            .navigationTitle("Data Access")
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    AllowAllButton(permissions: permissions) {
                        await changed()
                        done()
                    }
                    Button("Later") { done() }
                }
                .padding()
                .background(.bar)
            }
        }
        .interactiveDismissDisabled(permissions.isRequesting)
    }
}

private enum PermissionsText {
    static let intro = "iOS asks for each source in its own dialog; Orbit cannot grant itself anything. Orbit reads these sources and writes only when a mini-app you allowed runs an action."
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
        .buttonStyle(.borderedProminent)
        .disabled(permissions.isRequesting)
    }
}

private struct PermissionRow: View {
    let source: Permission
    let access: DataAccess?
    let request: () async -> Void

    var body: some View {
        HStack(alignment: .top) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title)
                    Text(source.explanation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: source.symbol)
            }
            Spacer()
            if let access, access.canRequest {
                Button("Allow") { Task { await request() } }
                    .buttonStyle(.bordered)
            } else {
                Text(access?.label ?? "Checking")
                    .font(.footnote)
                    .foregroundStyle(access.map(\.color) ?? .secondary)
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
    var color: Color {
        switch self {
        case .granted, .requested: .green
        case .limited, .writeOnly, .notDetermined: .orange
        case .denied, .restricted: .red
        case .unavailable: .secondary
        }
    }
}

extension DataPermissions {
    /// The row in Setup: how many sources Orbit can read.
    var status: SetupStatus {
        guard !access.isEmpty else { return SetupStatus("Checking", .secondary) }
        let available = Permission.allCases.filter { access[$0] != .unavailable }
        let readable = readable.count
        return readable == available.count
            ? SetupStatus("All allowed", .green)
            : SetupStatus("\(readable) of \(available.count)", .orange)
    }
}
