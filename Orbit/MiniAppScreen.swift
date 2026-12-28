import SwiftUI
import UIKit

struct MiniAppScreen: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot
    let healthNotice: HealthNotice?
    let slug: String?
    let pinned: Bool
    let actions: ActionRunner
    let executor: ExecutorService
    let health: any WebHealth
    let settings: MiniAppSettings
    var canEdit = true
    var justBuilt = false
    var canGoBack = false
    let close: () -> Void
    let closeApp: () -> Void
    let home: () -> Void
    let perform: (Action) -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    @State private var grantsShown = false
    @State private var settingsShown = false

    enum Action {
        case showWidgets, edit, delete, showVersions, requestHealth, requestHealthRecords, togglePin
        case saveSettings(MiniAppSettings)
    }

    var body: some View {
        content
            .scrollEdgeEffectHidden(hasSystemColumn, for: .top)
            .modifier(MiniAppToolbar(canGoBack: canGoBack, back: close, home: home) { title } actions: { toolbarActions })
            .background { QuietBackdrop(tint: app.tintColor) }
            .modifier(MiniAppActionPrompts(runner: actions))
            .sheet(isPresented: $grantsShown) {
                MiniAppGrantsSheet(app: app, runner: actions)
            }
            .sheet(isPresented: $settingsShown) {
                MiniAppSettingsSheet(app: app, settings: settings) { perform(.saveSettings($0)) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if app.isWebApp {
            WebAppView(app: app, executor: executor, health: health, close: closeApp, exit: home)
        } else if app.isWidgetOnly {
            widgetOnlyContent
        } else {
            layoutContent
        }
    }

    private var layoutContent: some View {
        MiniAppLayout(app: app, snapshot: snapshot, healthNotice: healthNotice, actions: actions,
                      requestAccess: { perform(.requestHealth) }, requestRecords: { perform(.requestHealthRecords) }) {
            if !app.widgets.families.isEmpty {
                widgetsRow
            }
            if let slug {
                Label("Executor · \(slug)", systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
                    .padding()
            }
        }
    }

    private var widgetOnlyContent: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                VStack(alignment: .leading, spacing: OrbitSpacing.m) {
                    if let healthNotice {
                        HealthNoticeView(notice: healthNotice, requestAccess: { perform(.requestHealth) },
                                         requestRecords: { perform(.requestHealthRecords) })
                    }
                    Label {
                        Text("Only widgets, no app. To add one, touch and hold the Home Screen or Lock Screen, tap Edit, "
                            + "then Add Widget, choose Orbit › App and pick “\(app.name)” in the widget's settings.")
                    } icon: {
                        Image(systemName: "square.grid.2x2")
                    }
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
                    WidgetPreviews(app: app, context: DataContext(snapshot: snapshot, date: timeline.date))
                }
                .padding()
            }
        }
    }

    private var title: some View {
        HStack(spacing: OrbitSpacing.xs) {
            OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 22)
            Text(app.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.primary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var widgetsRow: some View {
        Button { perform(.showWidgets) } label: {
            OrbitSettingsRow(title: "Widgets", symbol: "square.grid.2x2", detail: "Preview the Home Screen and Lock Screen sizes") {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, OrbitSpacing.m)
            .padding(.vertical, OrbitSpacing.s)
            .orbitPanel(radius: theme.panelRadius)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 560)
        .padding(.horizontal)
    }

    @ViewBuilder private var toolbarActions: some View {
        if canEdit {
            Button("Edit with AI", systemImage: "sparkles") { perform(.edit) }
                .labelStyle(.iconOnly)
        }
        Menu("More", systemImage: "ellipsis") { moreItems }
            .labelStyle(.iconOnly)
            .tint(theme.primary)
        if justBuilt {
            Button("Discard", systemImage: "trash", role: .destructive) { perform(.delete) }
                .labelStyle(.iconOnly)
        }
    }

    @ViewBuilder private var moreItems: some View {
        Section("\(app.name) · Executor") {
            if canEdit {
                Button("Edit with AI …", systemImage: "sparkles") { perform(.edit) }
            }
            Button("Versions …", systemImage: "clock.arrow.circlepath") { perform(.showVersions) }
            if !app.widgets.families.isEmpty {
                Button("Widgets", systemImage: "square.grid.2x2") { perform(.showWidgets) }
            }
            if !app.isWidgetOnly {
                PinMenuItems(app: .miniApp(app), pinned: pinned) { perform(.togglePin) }
            }
            if app.hasSettings {
                Button("Settings …", systemImage: "gearshape") { settingsShown = true }
            }
            if !app.actionIDs.isEmpty {
                Button("Action Permissions", systemImage: "hand.raised") { grantsShown = true }
            }
        }
        if justBuilt {
            Button("Discard", systemImage: "xmark.bin", role: .destructive) { perform(.delete) }
        } else {
            Button("Delete", systemImage: "trash", role: .destructive) { perform(.delete) }
        }
    }
}

struct WidgetGallerySheet: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot

    var body: some View {
        OrbitSheet(title: "Widgets: \(app.name)", tint: app.tintColor) {
            TimelineView(.everyMinute) { timeline in
                ScrollView {
                    WidgetPreviews(app: app, context: DataContext(snapshot: snapshot, date: timeline.date))
                        .padding(OrbitSpacing.m)
                }
            }
        }
    }
}

private struct WidgetPreviews: View {
    let app: MiniAppManifest
    let context: DataContext

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), alignment: .topLeading)], alignment: .leading, spacing: 28) {
            ForEach(app.widgets.families, id: \.self) { family in
                VStack(alignment: .leading, spacing: 8) {
                    Text(family.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    WidgetFrame(app: app, family: family, context: context)
                }
            }
        }
    }
}

private struct WidgetFrame: View {
    let app: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext

    var body: some View {
        let inset: CGFloat = family.isAccessory ? 10 : 0
        let size = CGSize(width: family.previewSize.width + 2 * inset, height: family.previewSize.height + 2 * inset)
        Color.clear
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .frame(maxWidth: size.width)
            .overlay {
                GeometryReader { proxy in
                    widget.scaleEffect(proxy.size.width / size.width, anchor: .topLeading)
                }
            }
    }

    @ViewBuilder private var widget: some View {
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
                .background { MiniAppWidgetBackground(tint: app.tintColor, fill: app.widgets.background) }
                .clipShape(.rect(cornerRadius: 22))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }
}

extension MiniAppWidgetFamily {
    var title: String {
        switch self {
        case .systemSmall: "Small"
        case .systemMedium: "Medium"
        case .systemLarge: "Large"
        case .systemExtraLargePortrait: "Extra large"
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
        case .systemExtraLargePortrait: CGSize(width: 364, height: 594)
        case .accessoryCircular: CGSize(width: 76, height: 76)
        case .accessoryRectangular: CGSize(width: 172, height: 76)
        case .accessoryInline: CGSize(width: 257, height: 26)
        }
    }
}

private struct HealthNoticeView: View {
    let notice: HealthNotice
    let requestAccess: () -> Void
    let requestRecords: () -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch notice {
            case .request:
                Label("This app shows Health data", systemImage: "heart.text.square")
                    .font(.headline)
                Text("Orbit asks once for all Health data. iOS then shows its own sheet: tap “Turn On All” and “Allow” there.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Allow All Health Data", systemImage: "checkmark.shield", action: requestAccess)
                    .orbitProminent()
            case .shareRecords(let records, let noData):
                Label(records.joined(separator: ", "), systemImage: "pills")
                    .font(.headline)
                    .foregroundStyle(OrbitTone.warning)
                Text("iOS shares medications and vision prescriptions one by one. Tap “Allow Medications & Vision” and choose in the iOS sheets what Orbit may see. Without access these values stay empty.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Allow Medications & Vision", systemImage: "checkmark.shield", action: requestRecords)
                    .orbitProminent()
                if !noData.isEmpty {
                    settingsHint(noData)
                }
            case .noData(let texts):
                settingsHint(texts)
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
        .padding()
        .orbitPanel(radius: theme.panelRadius)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func settingsHint(_ texts: [String]) -> some View {
        Label(texts.joined(separator: ", ") + " – allow in Health?", systemImage: "exclamationmark.triangle")
            .font(.headline)
            .foregroundStyle(OrbitTone.warning)
        Text("iOS doesn’t tell apps whether access was denied. Check in Settings › Apps › Orbit › Health that all data is turned on, or whether Health has data for it at all.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Button("Open Settings", systemImage: "gear") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .buttonStyle(.glass)
    }
}

struct MiniAppLayout<Footer: View>: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot
    let healthNotice: HealthNotice?
    let actions: ActionRunner
    let requestAccess: () -> Void
    let requestRecords: () -> Void
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                if let healthNotice {
                    HealthNoticeView(notice: healthNotice, requestAccess: requestAccess,
                                     requestRecords: requestRecords)
                        .padding()
                }
                renderer(date: timeline.date)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                footer()
            }
        }
    }

    private func renderer(date: Date) -> some View {
        MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: date), tint: app.tintColor)
            .environment(\.miniAppActions, actions.handler(for: app) { [snapshot = self.snapshot] in DataContext(snapshot: snapshot) })
    }
}
