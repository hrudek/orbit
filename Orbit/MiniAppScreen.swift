import SwiftUI
import UIKit

/// A mini-app full screen, like an app of its own: its content edge to edge and, floating over it, a small bar with
/// Back (when there is somewhere to go back to), its name, Edit (AI), More and Close, which returns to Home. On the
/// iPhone Duo there is no bar: Edit, More and Discard sit in the system bar (a column on the inner display, a top bar
/// on the cover display) before Home, which closes the app. The content slot (`renderer`) holds whatever draws the
/// app.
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
    /// Earlier versions, newest first; "Restore Previous Version" lists them.
    var history: [MiniAppHistory.Entry] = []
    /// Runs the actions of interactive components; the snapshot already holds the mini-app's state.
    let actions: ActionRunner
    /// What a web app's `orbit.executor` calls.
    let executor: ExecutorService
    /// What a web app's `orbit.data.get({ source: "health" })` reads.
    let health: any WebHealth
    /// Edit with AI is offered: Apple Intelligence writes layouts only, so it cannot edit a web app or widget-only item.
    var canEdit = true
    /// Executor's side of the conflict is a deletion.
    var executorDeleted = false
    /// Just built by the AI: the bar offers "Discard", the undo for an app the person doesn't like.
    var justBuilt = false
    /// Back in the system column does something other than Home (see `SystemColumnToolbar`).
    var canGoBack = false
    let close: () -> Void
    /// Leaves the app, back to where it was opened from: the page's `orbit.close()`.
    let closeApp: () -> Void
    let home: () -> Void
    let perform: (Action) -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    @State private var grantsShown = false

    enum Action {
        case showWidgets, edit, delete, sendToT3, takeExecutorVersion, requestHealth, requestHealthRecords
        case togglePin(PinPlace)
        case restore(MiniAppHistory.Entry)
    }

    private var status: String {
        if hasConflict { return "Conflict" }
        return source == nil ? "Only on this iPhone" : "Synced"
    }

    var body: some View {
        content
            // The bar goes empty rather than away, so the content, a web view included, keeps its identity.
            .safeAreaBar(edge: .top, spacing: 0) {
                if !hasSystemColumn { bar }
            }
            // On the Duo the navigation bar only hosts the column's items: no title and no scroll edge effect, so
            // the content runs to the top edge with no header band. Home's bar has the same inline, untitled
            // state, so going back changes nothing in the column. Elsewhere the floating bar keeps its effect.
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectHidden(hasSystemColumn, for: .top)
            .modifier(SystemColumnToolbar(visible: hasSystemColumn, canGoHome: true, canGoBack: canGoBack,
                                          back: close, home: home) { columnActions })
            .background { background }
            .modifier(MiniAppActionPrompts(runner: actions))
            .sheet(isPresented: $grantsShown) {
                MiniAppGrantsSheet(app: app, runner: actions)
            }
    }

    /// A web app's page fills the screen and scrolls itself; a layout scrolls with the notices and rows below it;
    /// a widget-only item shows its widgets and how to add one.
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
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                if let healthNotice {
                    HealthNoticeView(notice: healthNotice, requestAccess: { perform(.requestHealth) },
                                     requestRecords: { perform(.requestHealthRecords) })
                        .padding()
                }
                renderer(date: timeline.date)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                if !app.widgets.families.isEmpty {
                    widgetsRow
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

    /// The content slot of a layout app: the layout renderer.
    private func renderer(date: Date) -> some View {
        MiniAppView(node: app.layout, context: DataContext(snapshot: snapshot, date: date), tint: app.tintColor)
            .environment(\.miniAppActions, actions.handler(for: app) { [snapshot = self.snapshot] in DataContext(snapshot: snapshot) })
    }

    /// The name small on the left; Edit, More and Close on small floating surfaces on the right. No header block:
    /// content scrolls under the bar, and its scroll edge effect keeps the name readable. Close always leaves the
    /// app; stepping back (inside a web app or to the window it came from) is the separate Back chevron.
    private var bar: some View {
        HStack(spacing: OrbitSpacing.xs) {
            if canGoBack {
                barButton("Back", systemImage: "chevron.backward", action: close)
            }
            HStack(spacing: OrbitSpacing.xs) {
                OrbitAppIcon(symbol: app.symbol, tint: app.tintColor, size: 22)
                Text(app.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: OrbitSpacing.xs)
            ViewThatFits(in: .horizontal) {
                barActions(showsDiscard: justBuilt)
                barActions(showsDiscard: false)
            }
            barButton("Close", systemImage: "xmark", action: home)
        }
        .padding(.horizontal, OrbitSpacing.m)
        .padding(.vertical, OrbitSpacing.xxs)
    }

    private func barActions(showsDiscard: Bool) -> some View {
        HStack(spacing: OrbitSpacing.xs) {
            if showsDiscard {
                Button(role: .destructive) { perform(.delete) } label: {
                    Text("Discard")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, OrbitSpacing.s)
                        .frame(height: OrbitSpacing.smallControl)
                        .orbitSurface(.panel, in: Capsule())
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
            if canEdit {
                Button { perform(.edit) } label: {
                    Image(systemName: "sparkles")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                        .background(theme.accent.opacity(0.14), in: Circle())
                        .orbitSurface(.panel, in: Circle())
                        .orbitHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit with AI")
            }
            Menu {
                moreItems
            } label: {
                OrbitMoreLabel()
                    .orbitSurface(.panel, in: Circle())
                    .orbitHitTarget()
            }
        }
    }

    /// A round 32 pt control on the floating bar with a 44 pt tap area.
    private func barButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.primary)
                .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                .orbitSurface(.panel, in: Circle())
                .orbitHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// Edge to edge behind the content and the bars: the window surface with a wash of the app's color at the top.
    private var background: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(.regularMaterial)
            theme.windowFill
            LinearGradient(colors: [app.tintColor.opacity(theme.night ? 0.28 : 0.18), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 260)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var widgetsRow: some View {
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

    /// The bar's actions as symbol-only system bar items, in order: Edit with AI when the app can be edited, More,
    /// Discard while just built; Home follows.
    @ViewBuilder private var columnActions: some View {
        if canEdit {
            Button("Edit with AI", systemImage: "sparkles") { perform(.edit) }
                .labelStyle(.iconOnly)
        }
        Menu("More", systemImage: "ellipsis") { moreItems }
            .labelStyle(.iconOnly)
        if justBuilt {
            Button("Discard", systemImage: "trash", role: .destructive) { perform(.delete) }
                .labelStyle(.iconOnly)
        }
    }

    @ViewBuilder private var moreItems: some View {
        Section("\(app.name) · \(status)") {
            if canEdit {
                Button("Edit with AI …", systemImage: "sparkles") { perform(.edit) }
            }
            if !history.isEmpty {
                Menu("Restore Previous Version", systemImage: "clock.arrow.circlepath") {
                    ForEach(history) { entry in
                        Button { perform(.restore(entry)) } label: {
                            Text(entry.savedAt, format: .relative(presentation: .named))
                            Text(entry.manifest.summary ?? entry.manifest.name)
                        }
                    }
                }
            }
            if !app.widgets.families.isEmpty {
                Button("Widgets", systemImage: "square.grid.2x2") { perform(.showWidgets) }
            }
            PinMenuItems(isPinned: { pinned.contains($0) }, toggle: { perform(.togglePin($0)) })
            if hasConflict && executorDeleted {
                Button("Accept Executor deletion …", systemImage: "trash", role: .destructive) { perform(.takeExecutorVersion) }
            } else if hasConflict {
                Button("Use the Executor version", systemImage: "arrow.down.circle") { perform(.takeExecutorVersion) }
            }
            if !app.actionIDs.isEmpty {
                Button("Action Permissions", systemImage: "hand.raised") { grantsShown = true }
            }
            if canSendToT3 {
                Button("Send to T3 Code …", systemImage: "paperplane") { perform(.sendToT3) }
            }
        }
        if justBuilt {
            Button("Discard", systemImage: "xmark.bin", role: .destructive) { perform(.delete) }
        } else {
            Button("Delete", systemImage: "trash", role: .destructive) { perform(.delete) }
        }
    }
}

extension EnvironmentValues {
    /// The namespace launcher icons inside the navigation stack register in, so a mini-app zooms out of its icon
    /// and back into it. Nil elsewhere; there the app zooms from the middle of the screen.
    @Entry var miniAppZoom: Namespace.ID?
}

extension View {
    /// Makes this launcher icon the one `destination` zooms out of when it opens and back into when it closes.
    func miniAppZoomSource(_ destination: OrbitDestination?) -> some View {
        modifier(MiniAppZoomSource(destination: destination))
    }
}

private struct MiniAppZoomSource: ViewModifier {
    let destination: OrbitDestination?
    @Environment(\.miniAppZoom) private var namespace
    @Environment(\.orbitTheme) private var theme

    func body(content: Content) -> some View {
        if let destination, let namespace {
            content.matchedTransitionSource(id: destination, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: theme.appIconRadius, style: .continuous))
            }
        } else {
            content
        }
    }
}

struct WidgetGallery: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                WidgetPreviews(app: app, context: DataContext(snapshot: snapshot, date: timeline.date))
                    .padding()
            }
        }
        .navigationTitle("Widgets: \(app.name)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Every widget family the app has, each drawn at its Home Screen or Lock Screen size under its name.
private struct WidgetPreviews: View {
    let app: MiniAppManifest
    let context: DataContext

    var body: some View {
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
                Label("This app shows Health data", systemImage: "heart.text.square")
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
