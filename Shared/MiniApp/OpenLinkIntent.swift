#if os(iOS)
import AppIntents
import Foundation

/// Opens a widget link in the app it belongs to, such as Calendar for `calshow:`, without opening Orbit first.
/// A widget `Link` or `widgetURL` would go through Orbit, which iOS opens before the link.
public struct OpenLinkIntent: AppIntent {
    public static var title: LocalizedStringResource { "Open Link" }
    public static var isDiscoverable: Bool { false }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "Link") public var url: URL

    public init() {}

    public init(url: URL) {
        self.url = url
    }

    /// Only a link `MiniAppLink.allowed` accepts.
    public func perform() async throws -> some IntentResult & OpensIntent {
        guard let link = MiniAppLink.allowed(url.absoluteString) else { throw URLError(.unsupportedURL) }
        return .result(opensIntent: OpenURLIntent(link))
    }
}
#endif
