import SwiftUI
import UIKit
import EventKit
import WebKit

/// A web app's page, full bleed. The page may use the network over https and keeps its own storage
/// (localStorage, IndexedDB) in a data store per app; the main frame never leaves the page: links open in Safari.
struct WebAppView: View {
    let app: MiniAppManifest
    /// What `orbit.executor` calls.
    let executor: ExecutorService
    /// What `orbit.data.get({ source: "health" })` reads.
    let health: any WebHealth
    /// The page's own `orbit.close()`.
    let close: () -> Void
    /// The error screen's Close: leaves the app, like the bar's X.
    let exit: () -> Void
    @Environment(\.orbitTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.orbitSystemColumnWidth) private var systemColumnWidth
    @State private var phase = Phase.loading
    /// Bumped by Retry: a new page with a fresh coordinator.
    @State private var attempt = 0
    @State private var showsSpinner = false

    enum Phase {
        case loading, ready, failed
    }

    var body: some View {
        GeometryReader { proxy in
            if phase == .failed {
                ContentUnavailableView {
                    Label("This app can't run", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Orbit could not load this app's page.")
                } actions: {
                    Button("Retry", systemImage: "arrow.clockwise") {
                        phase = .loading
                        attempt += 1
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Close", action: exit)
                        .buttonStyle(.bordered)
                }
            } else {
                WebAppContainer(app: app, executor: executor, health: health, theme: webTheme(proxy.safeAreaInsets), close: close,
                                ready: { phase = .ready }, failed: { phase = .failed })
                    .id(attempt)
                    .ignoresSafeArea()
                    .overlay {
                        if phase == .loading, showsSpinner {
                            ProgressView()
                                .accessibilityLabel("Loading \(app.name)")
                        }
                    }
            }
        }
        // A page usually appears at once; the spinner only shows when it takes longer than 300 ms.
        .task(id: attempt) {
            showsSpinner = false
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { showsSpinner = true }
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
            safeArea: (Double(insets.top),
                       WebAppTheme.rightInset(safeArea: Double(insets.trailing), systemColumn: Double(systemColumnWidth)),
                       Double(insets.bottom), Double(insets.leading))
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
    let executor: ExecutorService
    let health: any WebHealth
    let theme: WebAppTheme
    let close: () -> Void
    let ready: () -> Void
    let failed: () -> Void

    func makeCoordinator() -> WebAppCoordinator {
        WebAppCoordinator(app: app, executor: executor, health: health)
    }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        coordinator.close = close
        coordinator.ready = ready
        coordinator.failed = failed
        return coordinator.makeWebView(theme: theme)
    }

    /// Only hands over new data and theme; the page never reloads for a SwiftUI update.
    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.close = close
        coordinator.update(theme: theme)
        // The page scrolls in UIKit, out of reach of SwiftUI's `scrollEdgeEffectHidden`: on the Duo no header band.
        webView.scrollView.topEdgeEffect.isHidden = context.environment.orbitSystemColumn
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: WebAppCoordinator) {
        coordinator.tearDown()
    }
}

/// Which open web apps have in-page history (pages that called history.pushState), so Orbit's Back steps back
/// inside the page before it closes the app. With two pages of one app open, Back belongs to the newest.
@MainActor @Observable
final class WebAppHistory {
    static let shared = WebAppHistory()
    private(set) var backable: Set<String> = []
    @ObservationIgnored private var pages = WebPageRegistry<WKWebView>()

    func canGoBack(_ id: String) -> Bool { backable.contains(id) }

    func goBack(_ id: String) {
        pages.current(id)?.goBack()
    }

    fileprivate func track(_ id: String, _ webView: WKWebView) {
        pages.add(webView, for: id)
        refresh(id)
    }

    fileprivate func update(_ id: String, _ webView: WKWebView) {
        if pages.current(id) === webView { refresh(id) }
    }

    fileprivate func forget(_ id: String, _ webView: WKWebView) {
        pages.remove(webView, for: id)
        refresh(id)
    }

    private func refresh(_ id: String) {
        if pages.current(id)?.canGoBack == true { backable.insert(id) } else { backable.remove(id) }
    }
}

@MainActor
final class WebAppCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    let app: MiniAppManifest
    var close: () -> Void = {}
    var ready: () -> Void = {}
    var failed: () -> Void = {}
    private let bridge: WebBridge
    private let resources: PackageSchemeHandler
    private var changeObservers: [any NSObjectProtocol] = []
    private var changeTask: Task<Void, Never>?
    private var theme: WebAppTheme?
    private weak var webView: WKWebView?
    private var loaded = false
    private var restarts = 0
    private var reportedErrors = 0
    private var historyObservation: NSKeyValueObservation?
    private var pendingQuestion: PendingQuestion?
    private let log = OrbitLog(source: .app, category: "webapp")

    init(app: MiniAppManifest, executor: ExecutorService, health: any WebHealth) {
        self.app = app
        resources = PackageSchemeHandler(WebAppResources(host: app.id, deploymentID: nil, web: app.web, files: [:]))
        bridge = WebBridge(app: app, system: WebEventKitSystem.shared) { _ in false }
        super.init()
        bridge.executor = { [weak executor] in executor?.webExecutor() }
        bridge.health = { [weak health] in health }
        bridge.confirm = { [weak self] confirmation in await self?.ask(confirmation) ?? false }
        changeObservers = [Notification.Name.EKEventStoreChanged, .orbitHealthDataChanged].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dataChanged() }
            }
        }
    }

    func makeWebView(theme: WebAppTheme) -> WKWebView {
        self.theme = theme
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: WebAppDocument.dataStoreID(for: app))
        configuration.setURLSchemeHandler(resources, forURLScheme: WebAppDocument.scheme)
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
        controller.addUserScript(WKUserScript(source: WebAppDocument.layoutScript,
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
        ready()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        documentFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        documentFailed(error)
    }

    /// The page itself did not load. Cancellations are Orbit's own policy decisions (a link opened in Safari, a
    /// reload replacing the load) and leave the page as it is.
    private func documentFailed(_ error: any Error) {
        let error = error as NSError
        let cancelled = (error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled)
            || (error.domain == "WebKitErrorDomain" && error.code == 102) // frame load interrupted by policy change
        guard !cancelled else { return }
        log.error("\(app.id): page failed to load: \(error.localizedDescription)")
        failed()
    }

    /// Loads the live deployment; the view serves its files until the next load.
    private func load() {
        resources.resources = WebAppResources.resolve(app, store: .shared)
        guard let webView, let web = resources.resources.web, web.html.utf8.count <= MiniAppWeb.maxHTMLBytes else {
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
        if let pendingQuestion, pendingQuestion.isOpen {
            pendingQuestion.alert?.dismiss(animated: false)
            pendingQuestion.answer(false)
        }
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
        for observer in changeObservers { NotificationCenter.default.removeObserver(observer) }
        changeObservers = []
    }

    // MARK: Bridge

    func reply(to message: WKScriptMessage) async -> (Any?, String?) {
        guard isOwnPage(message) else { return (nil, WebBridgeError(.permissionDenied, "not this app's page").reply) }
        switch await bridge.handle(message.body) {
        case .success(.reply(let value)):
            guard let data = try? value.encoded() else { return (nil, WebBridgeError(.unavailable, "no reply").reply) }
            return (String(decoding: data, as: UTF8.self), nil)
        case .success(.haptic(let style)):
            ActionRunner.haptic(style.rawValue)
            return ("null", nil)
        case .success(.close):
            close()
            return ("null", nil)
        case .failure(let error):
            return (nil, error.reply)
        }
    }

    /// Reminders, calendars or Health values changed (in this page, another app or on another device): tell the page
    /// once per burst.
    private func dataChanged() {
        changeTask?.cancel()
        changeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, let webView else { return }
            webView.evaluateJavaScript(WebAppDocument.dataChanged, in: nil, in: .page) { _ in }
        }
    }

    /// The native yes/no question before a delete. No answer (nothing to present on, another question open, the
    /// alert could not be shown, the app closed) counts as no.
    private func ask(_ confirmation: WebConfirmation) async -> Bool {
        guard pendingQuestion?.isOpen != true, var presenter = webView?.window?.rootViewController else { return false }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed { presenter = presented }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: WebConfirmation.question, message: confirmation.message, preferredStyle: .alert)
            let question = PendingQuestion(alert: alert, continuation: continuation)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in question.answer(false) })
            alert.addAction(UIAlertAction(title: confirmation.action, style: .destructive) { _ in question.answer(true) })
            pendingQuestion = question
            presenter.present(alert, animated: true)
            if alert.presentingViewController == nil { question.answer(false) }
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

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let target: WebNavigation.Target = action.targetFrame.map { $0.isMainFrame ? .mainFrame : .subframe } ?? .newWindow
        let kind: WebNavigation.Kind = switch action.navigationType {
        case .linkActivated: .link
        case .backForward: .backForward
        case .reload: .reload
        case .formSubmitted, .formResubmitted: .formSubmission
        default: .other
        }
        switch WebNavigation.decide(action.request.url, target: target, kind: kind, app: app.id, current: webView.url, loaded: loaded,
                                    download: action.shouldPerformDownload) {
        case .loadDocument:
            loaded = true
            return .allow
        case .allow:
            return .allow
        case .openOutside:
            openOutside(action.request.url)
            return .cancel
        case .cancel:
            log.info("\(app.id): blocked a navigation of the page")
            return .cancel
        }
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

/// A delete confirmation on screen; the first answer resumes the waiting call, later ones do nothing.
@MainActor
private final class PendingQuestion {
    private(set) weak var alert: UIAlertController?
    private var continuation: CheckedContinuation<Bool, Never>?

    init(alert: UIAlertController, continuation: CheckedContinuation<Bool, Never>) {
        self.alert = alert
        self.continuation = continuation
    }

    var isOpen: Bool { continuation != nil }

    func answer(_ yes: Bool) {
        continuation?.resume(returning: yes)
        continuation = nil
    }
}

/// The page's origin: serves one deployment's public files, 404 for anything else.
@MainActor
final class PackageSchemeHandler: NSObject, WKURLSchemeHandler {
    var resources: WebAppResources

    init(_ resources: WebAppResources) {
        self.resources = resources
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let url = task.request.url ?? URL(string: "\(WebAppDocument.scheme)://\(resources.host)/")!
        let answer = resources.respond(method: task.request.httpMethod, url: task.request.url)
        guard let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1",
                                             headerFields: answer.headers) else {
            task.didFailWithError(URLError(.badServerResponse))
            return
        }
        task.didReceive(response)
        task.didReceive(answer.body)
        task.didFinish()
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
