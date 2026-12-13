import SwiftUI
import UIKit

/// Settings › Datenzugriff: one row per source and "Alles erlauben".
struct PermissionsScreen: View {
    let permissions: DataPermissions
    let changed: () async -> Void

    var body: some View {
        List {
            Section {
                AllowAllButton(permissions: permissions, changed: changed)
            } footer: {
                Text(PermissionsText.intro)
            }
            Section("Quellen") {
                ForEach(Permission.allCases) { source in
                    PermissionRow(source: source, access: permissions.access[source]) {
                        await permissions.request([source])
                        await changed()
                    }
                }
            }
            Section {
                SettingsButton()
            } footer: {
                Text(PermissionsText.settings)
            }
        }
        .navigationTitle("Datenzugriff")
        .task { await permissions.refresh() }
    }
}

/// Offered once at first launch; "Später" leaves everything as it is.
struct PermissionsOnboarding: View {
    let permissions: DataPermissions
    let changed: () async -> Void
    let done: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Mini-Apps zeigen Termine, Erinnerungen, Wetter, Geburtstage, Bewegung und Gesundheitsdaten. Dafür braucht Orbit deine Erlaubnis.")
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
            .navigationTitle("Datenzugriff")
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    AllowAllButton(permissions: permissions) {
                        await changed()
                        done()
                    }
                    Button("Später") { done() }
                }
                .padding()
                .background(.bar)
            }
        }
        .interactiveDismissDisabled(permissions.isRequesting)
    }
}

private enum PermissionsText {
    static let intro = "iOS fragt für jede Quelle mit einem eigenen Dialog nach; Orbit kann sich nichts selbst erlauben. Orbit liest nur und ändert nichts an deinen Daten."
    static let settings = "Abgelehnte Zugriffe fragt iOS kein zweites Mal ab. Ändere sie in den Einstellungen bei Orbit, für Health in der Health-App unter Profil › Apps › Orbit. Der Fokus-Status ist noch nicht verfügbar."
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
                Label("Alles erlauben", systemImage: "checkmark.shield")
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
                Button("Erlauben") { Task { await request() } }
                    .buttonStyle(.bordered)
            } else {
                Text(access?.label ?? "Wird geprüft")
                    .font(.footnote)
                    .foregroundStyle(access.map(\.color) ?? .secondary)
            }
        }
    }
}

private struct SettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Einstellungen öffnen", systemImage: "gear") {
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
    /// The row in Einrichtung: how many sources Orbit can read.
    var status: SetupStatus {
        guard !access.isEmpty else { return SetupStatus("Wird geprüft", .secondary) }
        let available = Permission.allCases.filter { access[$0] != .unavailable }
        let readable = readable.count
        return readable == available.count
            ? SetupStatus("Alles erlaubt", .green)
            : SetupStatus("\(readable) von \(available.count)", .orange)
    }
}
