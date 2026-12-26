#if os(iOS)
import AppIntents
import WidgetKit

/// The refreshing tap on a widget whose app has executor queries: flips the `tapToggle` flag, then fetches those
/// queries. It runs in Orbit's process, in the background, because only the app can read the Executor credential.
public struct RefreshQueriesIntent: AppIntent {
    public static var title: LocalizedStringResource { "Refresh Widget Queries" }
    public static var isDiscoverable: Bool { false }
    public static var openAppWhenRun: Bool { false }
    public static var allowedExecutionTargets: IntentExecutionTargets { .main }

    /// Fetches the app's queries and returns after a few seconds at the latest; Orbit sets it at launch.
    @MainActor public static var fetch: (MiniAppManifest) async -> Void = { _ in }

    @Parameter(title: "App") public var app: String

    public init() {}

    public init(app: String) {
        self.app = app
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        guard let manifest = MiniAppStore.shared.manifest(id: app) else { return .result() }
        try MiniAppStateStore.shared.flipTapToggle(of: manifest)
        WidgetCenter.shared.reloadAllTimelines()
        await Self.fetch(manifest)
        return .result()
    }
}
#endif
