import SwiftUI

struct ContentView: View {
    let model: OrbitModel
    @State private var selection: MiniAppManifest.ID?
    @State private var widgetPreview: MiniAppManifest?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        NavigationSplitView {
            List(model.miniApps, selection: $selection) { app in
                MiniAppRow(app: app)
            }
            .navigationTitle("Orbit")
            .safeAreaInset(edge: .bottom) {
                Text("Version \(Bundle.main.marketingVersion)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 8)
            }
            .overlay {
                if model.miniApps.isEmpty {
                    ContentUnavailableView("Keine Mini-Apps", systemImage: "circle.hexagongrid")
                }
            }
        } detail: {
            if let app = selection.flatMap { model.manifest(id: $0) } {
                MiniAppScreen(app: app, snapshot: model.snapshot) {
                    widgetPreview = app
                }
            } else {
                ContentUnavailableView("Mini-App wählen", systemImage: "circle.hexagongrid")
            }
        }
        .sheet(item: $widgetPreview) { app in
            NavigationStack {
                WidgetGallery(app: app, snapshot: model.snapshot)
                    .toolbar {
                        Button("Fertig") { widgetPreview = nil }
                    }
            }
        }
        .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
            if sizeClass == .regular, selection == nil {
                selection = model.miniApps.first?.id
            }
        }
        .onOpenURL(perform: open)
        .task {
            // Screenshots open a screen directly: -OrbitRoute miniapp/<id> or widgets/<id>.
            if let route = UserDefaults.standard.string(forKey: "OrbitRoute"),
               let url = URL(string: "\(OrbitShared.urlScheme)://\(route)") {
                open(url)
            }
        }
    }

    /// `orbit://miniapp/<id>` opens a mini-app, `orbit://widgets/<id>` its widget preview.
    private func open(_ url: URL) {
        guard url.scheme == OrbitShared.urlScheme, let id = url.pathComponents.dropFirst().first,
              let app = model.manifest(id: id) else { return }
        selection = app.id
        if url.host() == "widgets" {
            widgetPreview = app
        }
    }
}

struct MiniAppRow: View {
    let app: MiniAppManifest

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: app.symbol)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(app.tintColor.gradient, in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.headline)
                if let summary = app.summary {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

extension Bundle {
    var marketingVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
