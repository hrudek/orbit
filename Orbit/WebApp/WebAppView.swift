import SwiftUI
import UIKit
import WebKit

/// A web app's page, full bleed. No network: Orbit's Content Security Policy comes before the page's markup, a
/// content rule list blocks every load but the page itself (the page does not load if the list cannot be
/// installed), every navigation after the first is cancelled, and the web view keeps nothing on disk.
struct WebAppView: View {
    let app: MiniAppManifest
    let snapshot: DataSnapshot
    let close: () -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @State private var failed = false

    var body: some View {
        GeometryReader { proxy in
            if failed {
                ContentUnavailableView("This app can't run", systemImage: "exclamationmark.triangle",
                                       description: Text("Orbit could not set up its sandbox. Close and open the app again."))
            } else {
                WebAppContainer(app: app, snapshot: snapshot, theme: webTheme(proxy.safeAreaInsets), close: close) {
                    failed = true
                }
                .ignoresSafeArea()
            }
        }
    }

    private func webTheme(_ insets: EdgeInsets) -> WebAppTheme {
        let dark = colorScheme == .dark
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        return WebAppTheme(
            dark: dark,
            tint: Self.css(app.tintColor, traits),
            background: Self.css(theme.windowFill, traits),
            surface: Self.css(theme.rowFill, traits),
            text: Self.css(theme.primary, traits),
            secondary: Self.css(theme.secondary, traits),
            radius: Double(theme.panelRadius - 6),
            fontSize: Double(UIFont.preferredFont(forTextStyle: .body).pointSize),
            safeArea: (Double(insets.top), Double(insets.trailing), Double(insets.bottom), Double(insets.leading))
        )
    }

    private static func css(_ color: Color, _ traits: UITraitCollection) -> String {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 1)
        UIColor(color).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return "rgba(\(byte(red)), \(byte(green)), \(byte(blue)), \((alpha * 1000).rounded() / 1000))"
    }
}

private struct WebAppContainer: UIViewRepresentable {
    let app: MiniAppManifest
    let snapshot: DataSnapshot
    let theme: WebAppTheme
    let close: () -> Void
    let failed: () -> Void

    func makeCoordinator() -> WebAppCoordinator {
        WebAppCoordinator(app: app)
    }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        coordinator.snapshot = snapshot
        coordinator.close = close
        coordinator.failed = failed
        return coordinator.makeWebView(theme: theme)
    }

    /// Only hands over new data and theme; the page never reloads for a SwiftUI update.
    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.snapshot = snapshot
        coordinator.close = close
        coordinator.update(theme: theme)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: WebAppCoordinator) {
        coordinator.tearDown()
    }
}

@MainActor
final class WebAppCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    let app: MiniAppManifest
    var snapshot = DataSnapshot()
    var close: () -> Void = {}
    var failed: () -> Void = {}
    private var bridge: WebBridge
    private var theme: WebAppTheme?
    private weak var webView: WKWebView?
    private var loaded = false
    private var restarts = 0
    private var reportedErrors = 0
    private let log = OrbitLog(source: .app, category: "webapp")

    init(app: MiniAppManifest) {
        self.app = app
        bridge = WebBridge(app: app)
    }

    func makeWebView(theme: WebAppTheme) -> WKWebView {
        self.theme = theme
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(NoLoadsSchemeHandler(), forURLScheme: WebAppDocument.scheme)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = false
        configuration.preferences.isFraudulentWebsiteWarningEnabled = false
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.allowsPictureInPictureMediaPlayback = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.dataDetectorTypes = []
        configuration.upgradeKnownHostsToHTTPS = false
        let controller = configuration.userContentController
        // WebKit has no public switch for WebRTC, which the CSP and the content rules do not cover.
        controller.addUserScript(WKUserScript(source: WebAppDocument.lockdownScript, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: .page))
        controller.addUserScript(WKUserScript(source: WebAppDocument.bootstrapScript(app: app, theme: theme),
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        controller.addScriptMessageHandler(WeakReplyHandler(self), contentWorld: .page, name: "orbit")
        controller.add(WeakHandler(self), contentWorld: .page, name: "orbitLog")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false
        #if DEBUG
        webView.isInspectable = true
        #endif
        self.webView = webView

        Task {
            guard let rules = await Self.contentRules() else {
                log.error("\(app.id): content rules unavailable, not loading")
                failed()
                return
            }
            controller.add(rules)
            load()
        }
        return webView
    }

    private func load() {
        guard let webView, let web = app.web, web.html.utf8.count <= MiniAppWeb.maxHTMLBytes else {
            log.error("\(app.id): no page to load")
            failed()
            return
        }
        loaded = false
        webView.loadHTMLString(WebAppDocument.prepare(web), baseURL: WebAppDocument.baseURL(for: app))
    }

    func update(theme: WebAppTheme) {
        guard theme != self.theme else { return }
        self.theme = theme
        webView?.evaluateJavaScript(WebAppDocument.themeUpdate(theme), in: nil, in: .page) { _ in }
    }

    func tearDown() {
        guard let webView else { return }
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.configuration.userContentController.removeAllUserScripts()
        webView.configuration.userContentController.removeAllContentRuleLists()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        self.webView = nil
    }

    // MARK: Content rules

    private static var compiledRules: WKContentRuleList?

    /// Compiled once per launch; nil when WebKit refuses the list, and then no page loads.
    private static func contentRules() async -> WKContentRuleList? {
        if let compiledRules { return compiledRules }
        let rules = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "orbit-webapp-no-network-1", encodedContentRuleList: WebAppDocument.contentRules)
        compiledRules = rules
        return rules
    }

    // MARK: Bridge

    func reply(to message: WKScriptMessage) -> (Any?, String?) {
        guard isOwnPage(message) else { return (nil, WebBridgeError(.permissionDenied, "not this app's page").reply) }
        switch bridge.handle(message.body, context: DataContext(snapshot: snapshot)) {
        case .success(.reply(let value)):
            guard let data = try? value.encoded() else { return (nil, WebBridgeError(.unavailable, "no reply").reply) }
            return (String(decoding: data, as: UTF8.self), nil)
        case .success(.close):
            close()
            return ("null", nil)
        case .failure(let error):
            return (nil, error.reply)
        }
    }

    /// JS errors and unhandled rejections: name and position only, at most 20 a page.
    func report(_ message: WKScriptMessage) {
        guard isOwnPage(message), reportedErrors < 20, let report = WebAppErrorReport(message.body) else { return }
        reportedErrors += 1
        log.error("\(app.id): \(report.logLine)")
    }

    /// The main frame of the page Orbit loaded, never a frame or a page navigated to.
    private func isOwnPage(_ message: WKScriptMessage) -> Bool {
        message.frameInfo.isMainFrame && message.webView === webView
            && message.frameInfo.securityOrigin.protocol == WebAppDocument.scheme && message.frameInfo.securityOrigin.host == app.id
    }

    // MARK: Navigation

    /// Only the first load of Orbit's own document; links, redirects, form posts, `location` changes and
    /// downloads are cancelled.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let initial = !loaded && action.targetFrame?.isMainFrame == true && action.navigationType == .other
            && action.request.url?.scheme == WebAppDocument.scheme && !action.shouldPerformDownload
        if initial {
            loaded = true
            return .allow
        }
        log.info("\(app.id): blocked a navigation")
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        response.isForMainFrame && response.response.url?.scheme == WebAppDocument.scheme && response.canShowMIMEType ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }

    func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo) async -> WKPermissionDecision {
        .deny
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        restarts += 1
        log.error("\(app.id): web content process ended (\(restarts))")
        guard restarts <= 3 else {
            failed()
            return
        }
        load()
    }
}

/// The page's origin serves nothing.
@MainActor
private final class NoLoadsSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        task.didFailWithError(URLError(.resourceUnavailable))
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// The user content controller keeps its handlers alive; these keep the coordinator weak.
@MainActor
private final class WeakReplyHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var target: WebAppCoordinator?

    init(_ target: WebAppCoordinator) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let target else { return (nil, WebBridgeError(.unavailable, "the app was closed").reply) }
        return target.reply(to: message)
    }
}

@MainActor
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebAppCoordinator?

    init(_ target: WebAppCoordinator) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.report(message)
    }
}
