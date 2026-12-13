import SwiftUI
import UIKit

struct SetupStatus {
    let text: String
    let color: Color

    init(_ text: String, _ color: Color) {
        self.text = text
        self.color = color
    }
}

struct SetupRow: View {
    let area: SetupArea
    let status: SetupStatus

    var body: some View {
        HStack {
            Label(area.title, systemImage: area.symbol)
            Spacer()
            Text(status.text)
                .font(.footnote)
                .foregroundStyle(status.color)
        }
    }
}

struct WidgetsScreen: View {
    let apps: [MiniAppManifest]
    let showPreview: (MiniAppManifest) -> Void

    var body: some View {
        List {
            Section {
                Steps([
                    "Halte eine freie Stelle auf dem Home-Bildschirm gedrückt und tippe auf „Bearbeiten“, dann auf „Widget hinzufügen“.",
                    "Suche „Orbit“ und wähle das Widget „Mini-App“ in der gewünschten Größe.",
                    "Halte das Widget gedrückt, tippe auf „Widget bearbeiten“ und wähle die Mini-App.",
                ])
            } header: {
                Text("Home-Bildschirm")
            }
            Section {
                Steps([
                    "Halte den Sperrbildschirm gedrückt und tippe auf „Anpassen“, dann auf „Sperrbildschirm“.",
                    "Tippe auf den Widget-Bereich und wähle unter „Orbit“ das Widget „Mini-App“.",
                    "Tippe auf das Widget und wähle die Mini-App.",
                ])
            } header: {
                Text("Sperrbildschirm")
            }
            Section("Mini-Apps mit Widget") {
                let withWidgets = apps.filter { !$0.widgets.families.isEmpty }
                ForEach(withWidgets) { app in
                    HStack {
                        MiniAppRow(app: app)
                        Spacer()
                        Button("Vorschau") { showPreview(app) }
                            .buttonStyle(.bordered)
                    }
                }
                if withWidgets.isEmpty {
                    Text("Keine Mini-App bringt ein Widget mit.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Widgets")
    }
}

struct WatchScreen: View {
    let state: WatchStatus.State
    let status: SetupStatus

    var body: some View {
        List {
            Section {
                LabeledContent("Status") {
                    Text(status.text)
                        .foregroundStyle(status.color)
                }
                Text(explanation)
                    .foregroundStyle(.secondary)
            }
            Section {
                Text("Zeigt deine heutigen Schritte und den Fortschritt zum Tagesziel auf dem Zifferblatt.")
                Steps([
                    "Halte das Zifferblatt der Apple Watch gedrückt und tippe auf „Bearbeiten“.",
                    "Wische bis zu den Komplikationen und tippe auf einen Platz.",
                    "Wähle unter „Orbit“ die Komplikation „Schritte“ und drücke die Digital Crown.",
                ])
            } header: {
                Text("Komplikation „Schritte“")
            }
            if state == .appMissing {
                Section("Orbit auf der Watch installieren") {
                    Steps([
                        "Öffne die Watch-App auf dem iPhone.",
                        "Tippe unter „Verfügbare Apps“ bei Orbit auf „Installieren“.",
                    ])
                }
            }
        }
        .navigationTitle("Watch")
    }

    private var explanation: String {
        switch state {
        case .checking: "Orbit prüft die Verbindung zur Apple Watch."
        case .unsupported: "Dieses Gerät kann keine Apple Watch koppeln."
        case .notPaired: "Mit diesem iPhone ist keine Apple Watch gekoppelt."
        case .appMissing: "Deine Apple Watch ist gekoppelt, Orbit ist dort aber noch nicht installiert."
        case .connected: "Orbit ist auf deiner Apple Watch installiert."
        }
    }
}

struct HealthScreen: View {
    let state: HealthAccessState
    let status: SetupStatus
    let recordsRequested: Bool
    let requestAccess: () -> Void
    let requestRecords: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                LabeledContent("Status") {
                    Text(status.text)
                        .foregroundStyle(status.color)
                }
            }
            if state != .unavailable {
                Section {
                    Steps([
                        "Tippe auf „Alle Health-Daten freigeben“.",
                        "iOS zeigt ein eigenes Fenster: Tippe dort auf „Alle aktivieren“ und dann auf „Erlauben“.",
                    ])
                    Button("Alle Health-Daten freigeben", systemImage: "checkmark.shield", action: requestAccess)
                } header: {
                    Text("Freigeben")
                } footer: {
                    Text("Orbit kann sich den Zugriff nicht selbst geben: Nur du schaltest die Daten im Fenster von iOS frei. Orbit liest sie nur, um sie in Mini-Apps und Widgets zu zeigen, und schreibt nichts in Health. Neue Datentypen nach einem Update fragt der Knopf erneut an.")
                }
                Section {
                    LabeledContent("Status") {
                        Text(recordsRequested ? "Angefragt" : "Nicht freigegeben")
                            .foregroundStyle(recordsRequested ? .green : .secondary)
                    }
                    Steps([
                        "Tippe auf „Medikamente & Sehhilfen freigeben“.",
                        "iOS zeigt zwei Fenster: eins für Medikamente, eins für Brillen- und Kontaktlinsenrezepte. Wähle dort aus, was Orbit sehen darf.",
                    ])
                    Button("Medikamente & Sehhilfen freigeben", systemImage: "pills", action: requestRecords)
                } header: {
                    Text("Medikamente & Sehhilfen")
                } footer: {
                    Text("Diese Daten gibt iOS nicht mit „Alle aktivieren“ frei, sondern nur einzeln. Neue Medikamente oder Rezepte gibst du hier erneut frei. Ohne Freigabe zeigen Mini-Apps „Keine Medikamente freigegeben“.")
                }
                Section {
                    Button("Einstellungen öffnen", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                } header: {
                    Text("Ändern")
                } footer: {
                    Text("iOS sagt Apps nicht, ob du einzelne Daten abgelehnt hast; abgelehnte Daten sehen für Orbit aus wie fehlende. Ändern kannst du das unter Einstellungen › Apps › Orbit › Health.")
                }
                Section("Nicht enthalten") {
                    Text("Gesundheitsakten (Orbit braucht dafür eine eigene Berechtigung, die mit einem späteren Update kommt), Impfnachweise und Trainingsrouten.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Health ist auf diesem Gerät nicht verfügbar.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Health")
    }
}

struct KeyboardScreen: View {
    let status: SetupStatus
    @State private var text = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                LabeledContent("Status") {
                    Text(status.text)
                        .foregroundStyle(status.color)
                }
            }
            Section {
                Steps([
                    "Tippe auf „Einstellungen öffnen“.",
                    "Tippe auf „Tastaturen“ und aktiviere „Orbit“.",
                ])
                Button("Einstellungen öffnen", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            } header: {
                Text("Aktivieren")
            } footer: {
                Text("Alternativ: Einstellungen › Allgemein › Tastatur › Tastaturen › Tastatur hinzufügen › Orbit.")
            }
            Section {
                TextField("Hier tippen", text: $text, axis: .vertical)
                    .lineLimit(3...6)
            } header: {
                Text("Ausprobieren")
            } footer: {
                Text("Halte beim Tippen die Globus-Taste gedrückt und wähle „Orbit“.")
            }
        }
        .navigationTitle("Tastatur")
    }
}

private struct Steps: View {
    let steps: [String]

    init(_ steps: [String]) {
        self.steps = steps
    }

    var body: some View {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
            Label {
                Text(step)
            } icon: {
                Image(systemName: "\(index + 1).circle.fill")
                    .foregroundStyle(.tint)
            }
        }
    }
}
