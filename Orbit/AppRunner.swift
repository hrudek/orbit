import SwiftUI
import UIKit

/// An app opened from Orbit, over the tabs. Close returns to where it was opened; Back only moves inside a web app.
struct AppRunner: View {
    let id: String
    let model: OrbitModel
    @State private var settingsShown = false
    @Environment(Navigator.self) private var navigator

    var body: some View {
        @Bindable var navigator = navigator
        NavigationStack(path: $navigator.runnerPath) {
            RunningApp(app: model.manifest(id: id), model: model, close: close)
                .navigationTitle(model.manifest(id: id)?.name ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .orbitPages(model)
        }
        .accessibilityAction(.escape, close)
        .sheet(isPresented: $settingsShown) {
            if let app = model.manifest(id: id) {
                MiniAppSettingsSheet(app: app, settings: model.settings[id] ?? MiniAppSettings()) { model.saveSettings($0, for: id) }
            }
        }
        .onAppear { if model.manifest(id: id) != nil { model.updateBoard { $0.launched(.miniApp(id)) } } }
    }

    private func close() {
        navigator.running = nil
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        RunnerControls(app: model.manifest(id: id), close: close)
        if let app = model.manifest(id: id) {
            ToolbarOverflowMenu {
                Button("App Info", systemImage: "info.circle") { navigator.runnerPath.append(.info(id)) }
                FavoriteButton(ref: .miniApp(id), model: model)
                if !app.widgets.families.isEmpty {
                    Button("Widgets", systemImage: "square.grid.2x2") { navigator.runnerPath.append(.widgets(id)) }
                }
                if app.hasSettings {
                    Button("App Settings", systemImage: "gearshape") { settingsShown = true }
                }
                if !model.isLocal(id) {
                    Button("Change App", systemImage: "wand.and.outline") { navigator.add([.describe(id)]) }
                }
            }
        }
    }
}

/// Close and, inside a web app's subpage, Back.
struct RunnerControls: ToolbarContent {
    let app: MiniAppManifest?
    let close: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Close App", systemImage: "xmark", role: .close, action: close)
        }
        .visibilityPriority(.high)
        if let app, WebAppHistory.shared.canGoBack(app.id) {
            ToolbarItem(placement: .topBarLeading) {
                Button("Back in \(app.name)", systemImage: "chevron.backward") { WebAppHistory.shared.goBack(app.id) }
            }
            .visibilityPriority(.high)
        }
    }
}

/// The app itself, shared with the standalone launch from a Home Screen icon.
struct RunningApp: View {
    let app: MiniAppManifest?
    let model: OrbitModel
    let close: () -> Void

    var body: some View {
        if let app, !app.isWidgetOnly {
            if app.isWebApp {
                WebAppView(app: app, executor: model.executor, health: model, close: close)
                    .id("\(app.id)@\(model.executor.installedVersion(of: app.id) ?? "\(app.version)")")
            } else {
                MiniAppLayout(app: app, model: model)
                    .modifier(MiniAppActionPrompts(runner: model.actions))
            }
        } else {
            ContentUnavailableView {
                Label("App not available", systemImage: "square.dashed")
            } description: {
                Text("This app is no longer installed in Orbit.")
            } actions: {
                Button("Close", action: close)
            }
        }
    }
}

private struct MiniAppLayout: View {
    let app: MiniAppManifest
    let model: OrbitModel

    var body: some View {
        let snapshot = model.actions.snapshot(model.snapshot, for: app)
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                VStack(spacing: OrbitSpacing.m) {
                    if let notice = model.healthNotice(for: app) {
                        HealthNoticeView(notice: notice, model: model)
                            .padding(OrbitSpacing.m)
                            .background(Color.orbitSurface, in: .rect(cornerRadius: BoardLayout.corner, style: .continuous))
                            .padding(.horizontal, OrbitSpacing.m)
                    }
                    MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: timeline.date), tint: app.tintColor)
                        .environment(\.miniAppActions, model.actions.handler(for: app) { DataContext(snapshot: snapshot) })
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color.orbitCanvas.ignoresSafeArea())
    }
}

struct HealthNoticeView: View {
    let notice: HealthNotice
    let model: OrbitModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: OrbitSpacing.xs) {
            switch notice {
            case .request:
                Label("This app shows Health data", systemImage: "heart.text.square")
                    .font(.headline)
                detail("Orbit asks once for all Health data. iOS then shows its own sheet: tap “Turn On All” and “Allow” there.")
                Button("Allow All Health Data") { Task { await model.requestHealthAccess() } }
                    .orbitProminent()
            case .shareRecords(let records, let noData):
                Label(records.joined(separator: ", "), systemImage: "pills")
                    .font(.headline)
                detail("iOS shares medications and vision prescriptions one by one. Choose in the iOS sheets what Orbit may see. Without access these values stay empty.")
                Button("Allow Medications & Vision") { Task { await model.requestHealthRecordAccess() } }
                    .orbitProminent()
                if !noData.isEmpty { settingsHint(noData) }
            case .noData(let texts):
                settingsHint(texts)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private func settingsHint(_ texts: [String]) -> some View {
        Label("No data for \(texts.joined(separator: ", "))", systemImage: "exclamationmark.triangle")
            .font(.headline)
        detail("iOS doesn’t tell apps whether access was denied. Check in Settings › Apps › Orbit › Health that all data is turned on, or whether Health has data for it at all.")
        Button("Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .buttonStyle(.bordered)
    }
}
