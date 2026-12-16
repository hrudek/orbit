import SwiftUI
import UIKit

@MainActor
enum HomeScreenIconRenderer {
    static func png(for app: MiniAppManifest) -> Data? {
        let symbol = AppShortcut.validIcon(app.symbol)
        let emoji = symbol.flatMap { AppShortcut.isSymbolName($0) ? nil : $0 }
        let initial = app.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1).uppercased()
        let content = Text(verbatim: emoji ?? initial)
            .font(.system(size: 180, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 360, height: 360)
            .background(app.tintColor.gradient)
            .background(.white)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer.uiImage?.pngData()
    }
}

struct HomeScreenSheet: View {
    let app: MiniAppManifest
    @Environment(\.dismiss) private var dismiss
    @State private var png: Data?
    @State private var installing = false
    @State private var shortcuts = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: OrbitSpacing.m) {
                    if let png, let image = UIImage(data: png) {
                        VStack(spacing: OrbitSpacing.xs) {
                            Image(uiImage: image)
                                .resizable()
                                .frame(width: 80, height: 80)
                                .clipShape(.rect(cornerRadius: 18))
                                .accessibilityHidden(true)
                            Text(app.name).font(.subheadline)
                        }
                    }
                    if shortcuts {
                        Text("Create a shortcut with Open Orbit App, choose “\(app.name)”, then use the shortcut menu to select Add to Home Screen.")
                        Link("Open Shortcuts", destination: URL(string: "shortcuts://create-shortcut")!)
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                            Task { await install() }
                        } label: {
                            Text(installing ? "Downloading…" : "Install")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(installing || png == nil)
                        Text("Allow the download, then Settings → Profile Downloaded → Install.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Use Shortcuts instead") { shortcuts = true }
                    }
                }
                .multilineTextAlignment(.center)
                .padding(OrbitSpacing.l)
            }
            .navigationTitle("Add to Home Screen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if shortcuts {
                        Button("Back", systemImage: "chevron.backward") { shortcuts = false }
                    } else {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            png = HomeScreenIconRenderer.png(for: app)
            failed = png == nil
        }
        .alert("Couldn’t download the profile", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Try again or use Shortcuts instead.")
        }
    }

    private func install() async {
        guard let png, !installing else { return }
        installing = true
        defer { installing = false }
        do {
            let profile = try WebClipProfile.data(id: app.id, label: app.name, icon: png)
            let server = try WebClipServer(profile: profile)
            if await server.install() {
                dismiss()
            } else {
                failed = true
            }
        } catch {
            failed = true
        }
    }
}
