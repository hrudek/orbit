import AppIntents
import SwiftUI
import WidgetKit

/// Reloads the app widgets' timelines, which read the calendar, reminders, Health and (once stale) the weather again.
/// With an app, its `tapToggle` flag flips first. Widgets of apps with executor queries use `RefreshQueriesIntent`.
struct RefreshWidgetIntent: AppIntent {
    static var title: LocalizedStringResource { "Refresh Widget" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "App") var toggledApp: String?

    init() {}

    init(manifest: MiniAppManifest) {
        toggledApp = manifest.widgets.tapToggle == nil ? nil : manifest.id
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadTimelines(ofKind: MiniAppWidget.kind) }
        if let toggledApp, let manifest = MiniAppStore.shared.manifest(id: toggledApp) {
            try MiniAppStateStore.shared.flipTapToggle(of: manifest)
        }
        return .result()
    }
}

/// What a tap on the widget does. Medium and larger Home Screen widgets open a tapped component's `link` or complete
/// its `completeReminder`, and refresh anywhere else; a small one opens its first drawn link, else refreshes. A
/// refreshing tap first flips the manifest's `tapToggle` flag. Links open through `OpenLinkIntent` and reminders
/// complete through `CompleteReminderIntent`, so Orbit stays closed. Lock Screen widgets and complications take no
/// buttons, so they open the app.
struct WidgetTap: ViewModifier {
    let manifest: MiniAppManifest
    let family: MiniAppWidgetFamily
    let context: DataContext
    @Environment(\.widgetContentMargins) private var margins

    func body(content: Content) -> some View {
        if family.isAccessory {
            content.widgetURL(OrbitShared.miniAppURL(id: manifest.id))
        } else {
            #if os(iOS)
            if family == .systemSmall, let link = manifest.widgets.layout(for: family)?.firstLink(in: context) {
                wholeWidget(content, intent: OpenLinkIntent(url: link))
            } else if !manifest.parsedQueries(ExecutorQuery.self).isEmpty {
                wholeWidget(content, intent: RefreshQueriesIntent(app: manifest.id))
            } else {
                wholeWidget(content, intent: RefreshWidgetIntent(manifest: manifest))
            }
            #else
            wholeWidget(content, intent: RefreshWidgetIntent(manifest: manifest))
            #endif
        }
    }

    /// Out over the content margins, so a tap at the widget's edge runs the intent too instead of opening Orbit.
    private func wholeWidget(_ content: Content, intent: some AppIntent) -> some View {
        Button(intent: intent) {
            content
                .environment(\.miniAppIsWidget, true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(margins)
                .contentShape(Rectangle())
        }
        .buttonStyle(Unstyled())
        .padding(EdgeInsets(top: -margins.top, leading: -margins.leading, bottom: -margins.bottom, trailing: -margins.trailing))
    }
}

/// The label as it is, without a pressed highlight.
private struct Unstyled: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
