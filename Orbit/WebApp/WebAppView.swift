import SwiftUI
import UIKit
import EventKit
import WebKit

/// A web app's page, full bleed. The page may use the network over https and keeps its own storage
/// (localStorage, IndexedDB) in a data store per app; the main frame never leaves the page: links open in Safari.
struct WebAppView: View {
    let app: MiniAppManifest
    let close: () -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @State private var failed = false

    var body: some View {
        GeometryReader { proxy in
            if failed {
                ContentUnavailableView("This app can't run", systemImage: "exclamationmark.triangle",
                                       description: Text("Orbit could not load this app's page. Close and open the app again."))
            } else {
                WebAppContainer(app: app, theme: webTheme(proxy.safeAreaInsets), close: close) {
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
    let theme: WebAppTheme
    let close: () -> Void
    let failed: () -> Void

    func makeCoordinator() -> WebAppCoordinator {
        WebAppCoordinator(app: app)
    }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        coordinator.close = close
        coordinator.failed = failed
        return coordinator.makeWebView(theme: theme)
    }

    /// Only hands over new data and theme; the page never reloads for a SwiftUI update.
    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.close = close
        coordinator.update(theme: theme)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: WebAppCoordinator) {
        coordinator.tearDown()
    }
}

/// Which open web apps have in-page history (pages that called history.pushState), so Orbit's Back steps back
/// inside the page before it closes the app.
@MainActor @Observable
final class WebAppHistory {
    static let shared = WebAppHistory()
    private(set) var backable: Set<String> = []
    @ObservationIgnored private var webViews: [String: WeakWebView] = [:]

    func canGoBack(_ id: String) -> Bool { backable.contains(id) }

    func goBack(_ id: String) {
        webViews[id]?.webView?.goBack()
    }

    fileprivate func track(_ id: String, _ webView: WKWebView) {
        webViews[id] = WeakWebView(webView: webView)
        update(id, webView)
    }

    fileprivate func update(_ id: String, _ webView: WKWebView) {
        guard webViews[id]?.webView === webView else { return }
        if webView.canGoBack { backable.insert(id) } else { backable.remove(id) }
    }

    fileprivate func forget(_ id: String, _ webView: WKWebView) {
        guard webViews[id]?.webView === webView else { return }
        webViews[id] = nil
        backable.remove(id)
    }

    private struct WeakWebView {
        weak var webView: WKWebView?
    }
}

@MainActor
final class WebAppCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    let app: MiniAppManifest
    var close: () -> Void = {}
    var failed: () -> Void = {}
    private let bridge: WebBridge
    private var changeObserver: (any NSObjectProtocol)?
    private var changeTask: Task<Void, Never>?
    private var theme: WebAppTheme?
    private weak var webView: WKWebView?
    private var loaded = false
    private var restarts = 0
    private var reportedErrors = 0
    private var historyObservation: NSKeyValueObservation?
    private let log = OrbitLog(source: .app, category: "webapp")

    init(app: MiniAppManifest) {
        self.app = app
        bridge = WebBridge(app: app, system: WebEventKitSystem.shared) { _ in false }
        super.init()
        bridge.confirm = { [weak self] confirmation in await self?.ask(confirmation) ?? false }
        changeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dataChanged() }
        }
    }

    func makeWebView(theme: WebAppTheme) -> WKWebView {
        self.theme = theme
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: WebAppDocument.dataStoreID(for: app))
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
        configuration.ignoresViewportScaleLimits = false
        let controller = configuration.userContentController
        controller.addUserScript(WKUserScript(source: WebAppDocument.nativeScript,
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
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
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false
        #if DEBUG
        webView.isInspectable = true
        #endif
        Self.lockZoom(webView.scrollView)
        self.webView = webView
        let app = app
        WebAppHistory.shared.track(app.id, webView)
        historyObservation = webView.observe(\.canGoBack) { webView, _ in
            MainActor.assumeIsolated { WebAppHistory.shared.update(app.id, webView) }
        }
        load()
        return webView
    }

    /// An app's page never zooms and only bounces when it has something to scroll. WebKit resets the zoom
    /// limits from the viewport on each load, so this runs again once the page is there.
    private static func lockZoom(_ scrollView: UIScrollView) {
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 1
        scrollView.zoomScale = 1
        scrollView.bouncesZoom = false
        scrollView.pinchGestureRecognizer?.isEnabled = false
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.bouncesHorizontally = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Self.lockZoom(webView.scrollView)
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
        historyObservation = nil
        WebAppHistory.shared.forget(app.id, webView)
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.configuration.userContentController.removeAllUserScripts()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        self.webView = nil
        changeTask?.cancel()
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
        changeObserver = nil
    }

    // MARK: Bridge

    func reply(to message: WKScriptMessage) async -> (Any?, String?) {
        guard isOwnPage(message) else { return (nil, WebBridgeError(.permissionDenied, "not this app's page").reply) }
        switch await bridge.handle(message.body) {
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

    /// Reminders or calendars changed (in this page, another app or on another device): tell the page once per burst.
    private func dataChanged() {
        changeTask?.cancel()
        changeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, let webView else { return }
            webView.evaluateJavaScript(WebAppDocument.dataChanged, in: nil, in: .page) { _ in }
        }
    }

    /// The native yes/no question before a delete. No answer (nothing to present on) counts as no.
    private func ask(_ confirmation: WebConfirmation) async -> Bool {
        guard var presenter = webView?.window?.rootViewController else { return false }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: WebConfirmation.question, message: confirmation.message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: confirmation.action, style: .destructive) { _ in continuation.resume(returning: true) })
            presenter.present(alert, animated: true)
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

    /// The main frame loads Orbit's document once and never leaves it: a tapped link or a new window opens in
    /// Safari (or the app the URL belongs to), anything else is cancelled. Frames inside the page load freely.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .cancel }
        let url = action.request.url
        if let frame = action.targetFrame, !frame.isMainFrame { return .allow }
        if action.targetFrame != nil, !loaded, action.navigationType == .other, url?.scheme == WebAppDocument.scheme {
            loaded = true
            return .allow
        }
        if action.navigationType == .backForward, url?.scheme == WebAppDocument.scheme, url?.host == app.id {
            return .allow
        }
        if action.targetFrame == nil || action.navigationType == .linkActivated {
            openOutside(url)
        } else {
            log.info("\(app.id): blocked a navigation of the page")
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame else { return response.canShowMIMEType ? .allow : .cancel }
        return response.response.url?.scheme == WebAppDocument.scheme && response.canShowMIMEType ? .allow : .cancel
    }

    /// `window.open` and `target=_blank`: no second web view, the URL opens outside Orbit.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        openOutside(action.request.url)
        return nil
    }

    private func openOutside(_ url: URL?) {
        guard let url, let scheme = url.scheme?.lowercased(), scheme != WebAppDocument.scheme,
              !["about", "data", "blob", "javascript"].contains(scheme) else { return }
        UIApplication.shared.open(url)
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
        return await target.reply(to: message)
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
