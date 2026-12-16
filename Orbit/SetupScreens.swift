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

struct WidgetsScreen: View {
    let apps: [MiniAppManifest]
    let showPreview: (MiniAppManifest) -> Void

    var body: some View {
        OrbitList {
            Section {
                Steps([
                    "Touch and hold an empty spot on the Home Screen, then tap Edit and Add Widget.",
                    "Search for Orbit and choose the “App” widget in the size you want.",
                    "Touch and hold the widget, tap Edit Widget and choose the app.",
                ])
            } header: {
                Text("Home Screen")
            }
            Section {
                Steps([
                    "Touch and hold the Lock Screen, then tap Customize and Lock Screen.",
                    "Tap the widget area and, under Orbit, choose the “App” widget.",
                    "Tap the widget and choose the app.",
                ])
            } header: {
                Text("Lock Screen")
            }
            Section {
                NavigationLink(value: OrbitDestination.transparentWidgets) {
                    Label("Transparent widgets", systemImage: "square.dashed")
                }
            } footer: {
                Text("Widgets of apps with a wallpaper background show the Home Screen wallpaper behind them.")
            }
            Section("Apps with a widget") {
                let withWidgets = apps.filter { !$0.widgets.families.isEmpty }
                ForEach(withWidgets) { app in
                    HStack {
                        MiniAppRow(app: app)
                        Spacer()
                        Button("Preview") { showPreview(app) }
                            .buttonStyle(.bordered)
                    }
                }
                if withWidgets.isEmpty {
                    Text("No app includes a widget.")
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
    let leftOut: [String]

    var body: some View {
        OrbitList {
            Section {
                LabeledContent("Status") {
                    Text(status.text)
                        .foregroundStyle(status.color)
                }
                Text(explanation)
                    .foregroundStyle(.secondary)
            }
            Section {
                Text("Orbit on Apple Watch shows your apps from this iPhone. Its complication shows one of them on the watch face.")
                Steps([
                    "Touch and hold the Apple Watch face, then tap Edit.",
                    "Swipe to the complications and tap a slot.",
                    "Under Orbit, choose an “App” complication and press the Digital Crown.",
                ])
            } header: {
                Text("App complication")
            }
            if !leftOut.isEmpty {
                Section("Not on the watch") {
                    Text("Too large to send to the watch: \(leftOut.formatted(.list(type: .and))).")
                        .foregroundStyle(.orange)
                }
            }
            if state == .appMissing {
                Section("Install Orbit on the watch") {
                    Steps([
                        "Open the Watch app on your iPhone.",
                        "Under Available Apps, tap Install next to Orbit.",
                    ])
                }
            }
        }
        .navigationTitle("Watch")
    }

    private var explanation: String {
        switch state {
        case .checking: "Orbit is checking the connection to your Apple Watch."
        case .unsupported: "This device cannot pair with an Apple Watch."
        case .notPaired: "No Apple Watch is paired with this iPhone."
        case .appMissing: "Your Apple Watch is paired, but Orbit is not installed on it yet."
        case .connected: "Orbit is installed on your Apple Watch."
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
        OrbitList {
            Section {
                LabeledContent("Status") {
                    Text(status.text)
                        .foregroundStyle(status.color)
                }
            }
            if state != .unavailable {
                Section {
                    Steps([
                        "Tap Allow All Health Data.",
                        "iOS shows its own sheet: tap Turn On All, then Allow.",
                    ])
                    Button("Allow all Health data", systemImage: "checkmark.shield", action: requestAccess)
                } header: {
                    Text("Allow access")
                } footer: {
                    Text("Orbit can’t give itself access: only you turn data on in the iOS sheet. Orbit only reads it to show in apps and widgets, and never writes to Health. After an update, the button asks again for any new data types.")
                }
                Section {
                    LabeledContent("Status") {
                        Text(recordsRequested ? "Requested" : "Not allowed")
                            .foregroundStyle(recordsRequested ? .green : .secondary)
                    }
                    Steps([
                        "Tap Allow medications & vision prescriptions.",
                        "iOS shows two sheets: one for medications, one for glasses and contact lens prescriptions. Choose what Orbit may see.",
                    ])
                    Button("Allow medications & vision prescriptions", systemImage: "pills", action: requestRecords)
                } header: {
                    Text("Medications & vision prescriptions")
                } footer: {
                    Text("iOS doesn’t include these in Turn On All; you allow them one by one. Allow new medications or prescriptions here again. Without access, apps show that none are shared.")
                }
                Section {
                    Button("Open Settings", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                } header: {
                    Text("Change")
                } footer: {
                    Text("iOS doesn’t tell apps which data you declined; declined data looks missing to Orbit. You can change this under Settings › Apps › Orbit › Health.")
                }
                Section("Not included") {
                    Text("Health records (Orbit needs its own permission for them, coming in a later update), vaccination records and workout routes.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Health isn’t available on this device.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Health")
    }
}

struct Steps: View {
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
