import SwiftUI

struct MiniApp: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let summary: String

    static let placeholders = [
        MiniApp(id: "home", name: "Übersicht", symbol: "circle.hexagongrid", summary: "Hier erscheinen deine Mini-Apps."),
        MiniApp(id: "widgets", name: "Widgets", symbol: "square.grid.2x2", summary: "Widgets für Home- und Sperrbildschirm."),
        MiniApp(id: "watch", name: "Watch", symbol: "applewatch", summary: "Komplikationen und Inhalte für die Apple Watch."),
        MiniApp(id: "keyboard", name: "Tastatur", symbol: "keyboard", summary: "Die Orbit-Tastatur in den Einstellungen aktivieren."),
    ]
}

struct ContentView: View {
    @State private var selection: MiniApp.ID?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        NavigationSplitView {
            List(MiniApp.placeholders, selection: $selection) { app in
                Label(app.name, systemImage: app.symbol)
            }
            .navigationTitle("Orbit")
        } detail: {
            if let app = MiniApp.placeholders.first(where: { $0.id == selection }) {
                MiniAppPlaceholder(app: app, wide: horizontalSizeClass == .regular)
            } else {
                ContentUnavailableView("Mini-App wählen", systemImage: "circle.hexagongrid")
            }
        }
        .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
            if sizeClass == .regular, selection == nil {
                selection = MiniApp.placeholders.first?.id
            }
        }
    }
}

struct MiniAppPlaceholder: View {
    let app: MiniApp
    let wide: Bool

    var body: some View {
        let layout = wide
            ? AnyLayout(HStackLayout(alignment: .center, spacing: 32))
            : AnyLayout(VStackLayout(spacing: 16))
        layout {
            Image(systemName: app.symbol)
                .font(.system(size: wide ? 96 : 64))
                .foregroundStyle(.tint)
            VStack(alignment: wide ? .leading : .center, spacing: 8) {
                Text(app.name).font(.largeTitle.bold())
                Text(app.summary).foregroundStyle(.secondary)
                Text("Version \(Bundle.main.marketingVersion)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(wide ? .leading : .center)
        }
        .padding()
        .navigationTitle(app.name)
    }
}

extension Bundle {
    var marketingVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
