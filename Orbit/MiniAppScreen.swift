import SwiftUI
import UIKit

/// A mini-app as a standalone app window: icon, name, sync state, Close, Edit (AI) and More. The manifest's
/// layout renders the content.
struct MiniAppScreen: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot
    let healthNotice: HealthNotice?
    /// Who published it to Executor; nil when it only exists on this phone.
    let source: String?
    let hasConflict: Bool
    let canSendToT3: Bool
    /// Where the mini-app is pinned.
    let pinned: Set<PinPlace>
    /// Runs the actions of interactive components; the snapshot already holds the mini-app's state.
    let actions: ActionRunner
    let close: () -> Void
    let perform: (Action) -> Void
    @Environment(\.orbitTheme) private var theme
    @State private var grantsShown = false

    enum Action {
        case showWidgets, edit, delete, sendToT3, takeExecutorVersion, requestHealth, requestHealthRecords
        case togglePin(PinPlace)
    }

    private var subtitle: String {
        if hasConflict { return "Mini-app · conflict" }
        return source == nil ? "Mini-app · local" : "Mini-app · synced"
    }

    var body: some View {
        OrbitWindow(title: app.name, subtitle: subtitle, icon: .app(symbol: app.symbol, tint: app.tintColor), tint: app.tintColor,
                    close: close) {
            OrbitEditButton { perform(.edit) }
            more
        } content: {
            TimelineView(.everyMinute) { timeline in
                ScrollView {
                    if let healthNotice {
                        HealthNoticeView(notice: healthNotice, requestAccess: { perform(.requestHealth) },
                                         requestRecords: { perform(.requestHealthRecords) })
                            .padding()
                    }
                    MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: timeline.date), tint: app.tintColor)
                        .environment(\.miniAppActions, actions.handler(for: app) { [snapshot = self.snapshot] in DataContext(snapshot: snapshot) })
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                    if !app.widgets.families.isEmpty {
                        Button { perform(.showWidgets) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "square.grid.2x2")
                                    .foregroundStyle(theme.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Widgets")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.primary)
                                    Text("Preview the Home Screen and Lock Screen sizes")
                                        .font(.caption)
                                        .foregroundStyle(theme.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(theme.tertiary)
                            }
                            .padding(14)
                            .orbitSurface(.row, radius: theme.panelRadius - 6)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: 560)
                        .padding(.horizontal)
                    }
                    if hasConflict {
                        Label("Conflict · keeping the version on this iPhone", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding()
                    } else if let source {
                        Label("Synced with Executor · \(source)", systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote)
                            .foregroundStyle(theme.secondary)
                            .padding()
                    }
                }
            }
        }
        .modifier(MiniAppActionPrompts(runner: actions))
        .sheet(isPresented: $grantsShown) {
            MiniAppGrantsSheet(app: app, runner: actions)
        }
    }

    private var more: some View {
        Menu {
            Button("Edit with AI …", systemImage: "sparkles") { perform(.edit) }
            if !app.widgets.families.isEmpty {
                Button("Widgets", systemImage: "square.grid.2x2") { perform(.showWidgets) }
            }
            PinMenuItems(isPinned: { pinned.contains($0) }, toggle: { perform(.togglePin($0)) })
            if hasConflict {
                Button("Use the Executor version", systemImage: "arrow.down.circle") { perform(.takeExecutorVersion) }
            }
            if !app.actionIDs.isEmpty {
                Button("Action Permissions", systemImage: "hand.raised") { grantsShown = true }
            }
            if canSendToT3 {
                Button("Send to T3 Code …", systemImage: "paperplane") { perform(.sendToT3) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { perform(.delete) }
        } label: {
            OrbitMoreLabel()
        }
    }
}

struct WidgetGallery: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let context = DataContext(snapshot: snapshot, date: timeline.date)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), alignment: .top)], alignment: .leading, spacing: 28) {
                    ForEach(app.widgets.families, id: \.self) { family in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(family.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            WidgetFrame(app: app, family: family, context: context)
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Widgets: \(app.name)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WidgetFrame: View {
    let app: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext

    var body: some View {
        let size = family.previewSize
        if family.isAccessory {
            MiniAppWidgetContent(manifest: app, family: family, context: context)
                .frame(width: size.width, height: size.height)
                .padding(10)
                .background(Color.black.gradient, in: .rect(cornerRadius: 18))
                .environment(\.colorScheme, .dark)
        } else {
            MiniAppWidgetContent(manifest: app, family: family, context: context)
                .padding(16)
                .frame(width: size.width, height: size.height)
                .background { MiniAppWidgetBackground(tint: app.tintColor) }
                .clipShape(.rect(cornerRadius: 22))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }
}

private extension MiniAppWidgetFamily {
    var title: String {
        switch self {
        case .systemSmall: "Small"
        case .systemMedium: "Medium"
        case .systemLarge: "Large"
        case .accessoryCircular: "Lock Screen circular"
        case .accessoryRectangular: "Lock Screen rectangular"
        case .accessoryInline: "Lock Screen inline"
        }
    }

    var previewSize: CGSize {
        switch self {
        case .systemSmall: CGSize(width: 170, height: 170)
        case .systemMedium: CGSize(width: 364, height: 170)
        case .systemLarge: CGSize(width: 364, height: 382)
        case .accessoryCircular: CGSize(width: 76, height: 76)
        case .accessoryRectangular: CGSize(width: 172, height: 76)
        case .accessoryInline: CGSize(width: 257, height: 26)
        }
    }
}

/// Asks for Health access, or says which Health data is missing.
private struct HealthNoticeView: View {
    let notice: HealthNotice
    let requestAccess: () -> Void
    let requestRecords: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch notice {
            case .request:
                Label("This mini-app shows Health data", systemImage: "heart.text.square")
                    .font(.headline)
                Text("Orbit asks once for all Health data. iOS then shows its own sheet: tap “Turn On All” and “Allow” there.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Allow All Health Data", systemImage: "checkmark.shield", action: requestAccess)
                    .buttonStyle(.borderedProminent)
            case .shareRecords(let records, let noData):
                Label(records.joined(separator: ", "), systemImage: "pills")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Text("iOS shares medications and vision prescriptions one by one. Tap “Allow Medications & Vision” and choose in the iOS sheets what Orbit may see. Without access these values stay empty.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Allow Medications & Vision", systemImage: "checkmark.shield", action: requestRecords)
                    .buttonStyle(.borderedProminent)
                if !noData.isEmpty {
                    settingsHint(noData)
                }
            case .noData(let texts):
                settingsHint(texts)
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 16))
        .frame(maxWidth: .infinity)
    }

    /// Sources without data that the Health settings switch on.
    @ViewBuilder
    private func settingsHint(_ texts: [String]) -> some View {
        Label(texts.joined(separator: ", ") + " – allow in Health?", systemImage: "exclamationmark.triangle")
            .font(.headline)
            .foregroundStyle(.orange)
        Text("iOS doesn’t tell apps whether access was denied. Check in Settings › Apps › Orbit › Health that all data is turned on, or whether Health has data for it at all.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Button("Open Settings", systemImage: "gear") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .buttonStyle(.bordered)
    }
}
