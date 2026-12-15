import UIKit
import WebKit

/// `PageRendering` in throwaway web views, one per viewport, behind Orbit's window and outside the screen. Each has
/// its own non-persistent data store, a content rule list and policy that close the network, and `ProbeWebSystem`
/// behind `window.orbit`. Runs only while Orbit is in the foreground: in the background WebKit may not run pages.
struct WebRenderProbe: PageRendering {
    func render(_ app: MiniAppManifest, files: [String: OrbitPackage.PublicFile]) async throws -> [RenderProbeReport] {
        try await Self.run(app, files: files)
    }

    @MainActor private static var rules: WKContentRuleList?

    @MainActor
    private static func run(_ app: MiniAppManifest, files: [String: OrbitPackage.PublicFile]) async throws -> [RenderProbeReport] {
        guard UIApplication.shared.applicationState == .active else {
            throw RenderProbeUnavailable(reason: "Orbit is not in the foreground")
        }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else {
            throw RenderProbeUnavailable(reason: "no window to render in")
        }
        let rules = try await contentRules()
        let phone = RenderProbePage(app: app, viewport: .phone, rules: rules, files: files)
        let duo = RenderProbePage(app: app, viewport: .duo, rules: rules, files: files)
        defer {
            phone.tearDown()
            duo.tearDown()
        }
        async let phoneReport = phone.run(in: window)
        async let duoReport = duo.run(in: window)
        return try await [phoneReport, duoReport]
    }

    @MainActor
    private static func contentRules() async throws -> WKContentRuleList {
        if let rules { return rules }
        let compiled: WKContentRuleList?
        do {
            compiled = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "orbit-render-probe",
                                                                                         encodedContentRuleList: RenderProbe.contentRules)
        } catch {
            throw RenderProbeUnavailable(reason: "the content rules did not compile: \(error.localizedDescription)")
        }
        guard let compiled else { throw RenderProbeUnavailable(reason: "the content rules did not compile") }
        try Task.checkCancellation()
        rules = compiled
        return compiled
    }
}

@MainActor
private final class RenderProbePage: NSObject, WKNavigationDelegate, WKUIDelegate {
    let app: MiniAppManifest
    let viewport: RenderProbeViewport
    private let webView: WKWebView
    private let bridge: WebBridge
    private var loaded = false
    private var load: CheckedContinuation<Void, any Error>?
    private var script: CheckedContinuation<String, any Error>?
    /// Executor calls: the probe never answers them while the page runs.
    private var held: [CheckedContinuation<Void, Never>] = []
    private var waitsOnExecutor = false

    init(app: MiniAppManifest, viewport: RenderProbeViewport, rules: WKContentRuleList, files: [String: OrbitPackage.PublicFile]) {
        self.app = app
        self.viewport = viewport
        bridge = WebBridge(app: app, system: ProbeWebSystem()) { _ in false }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(PackageSchemeHandler(WebAppResources(host: app.id, deploymentID: nil, web: app.web, files: files)),
                                         forURLScheme: WebAppDocument.scheme)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isFraudulentWebsiteWarningEnabled = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.dataDetectorTypes = []
        let controller = configuration.userContentController
        controller.add(rules)
        for source in [RenderProbe.collectorScript, WebAppDocument.nativeScript,
                       WebAppDocument.bootstrapScript(app: app, theme: viewport.theme), WebAppDocument.layoutScript] {
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
        webView = WKWebView(frame: CGRect(x: -viewport.width - 2000, y: 0, width: viewport.width, height: viewport.height),
                            configuration: configuration)
        super.init()
        controller.addScriptMessageHandler(ProbeReplyHandler(self), contentWorld: .page, name: "orbit")
        controller.add(IgnoredMessages(), contentWorld: .page, name: "orbitLog")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
    }

    func run(in window: UIWindow) async throws -> RenderProbeReport {
        guard let web = app.web else { throw RenderProbeUnavailable(reason: "not a web app") }
        window.insertSubview(webView, at: 0)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                load = continuation
                webView.loadHTMLString(WebAppDocument.prepare(web, extraHead: RenderProbe.head), baseURL: WebAppDocument.baseURL(for: app))
            }
            try await Task.sleep(for: RenderProbe.settle)
            let json = try await withCheckedThrowingContinuation { continuation in
                script = continuation
                webView.callAsyncJavaScript(RenderProbe.inspectCall, arguments: [:], in: nil, in: .page) { [weak self] result in
                    self?.inspected(result)
                }
            }
            guard let report = RenderProbeReport(viewport: viewport.label, json: json, waitsOnExecutor: waitsOnExecutor) else {
                throw RenderProbeUnavailable(reason: "the page's report was unreadable")
            }
            return report
        } onCancel: {
            Task { @MainActor [weak self] in self?.fail(CancellationError()) }
        }
    }

    func tearDown() {
        fail(CancellationError())
        held.forEach { $0.resume() }
        held = []
        webView.stopLoading()
        let controller = webView.configuration.userContentController
        controller.removeAllScriptMessageHandlers()
        controller.removeAllUserScripts()
        controller.removeAllContentRuleLists()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
    }

    private func fail(_ error: any Error) {
        load?.resume(throwing: error)
        load = nil
        script?.resume(throwing: error)
        script = nil
    }

    private func inspected(_ result: Result<Any, any Error>) {
        switch result {
        case .success(let json as String):
            script?.resume(returning: json)
            script = nil
        case .success:
            fail(RenderProbeUnavailable(reason: "the page's report was not text"))
        case .failure(let error):
            fail(RenderProbeUnavailable(reason: "the check did not run: \(error.localizedDescription)"))
        }
    }

    // MARK: Bridge

    func reply(to message: WKScriptMessage) async -> (Any?, String?) {
        guard message.frameInfo.isMainFrame, message.webView === webView else {
            return (nil, WebBridgeError(.permissionDenied, "not this app's page").reply)
        }
        switch WebBridgeCall.parse(message.body, timeZone: bridge.timeZone) {
        case .success(.executorCall), .success(.executorSearch), .success(.executorDescribe):
            waitsOnExecutor = true
            await withCheckedContinuation { held.append($0) }
            return (nil, WebBridgeError(.unavailable, "the check ended").reply)
        default:
            break
        }
        switch await bridge.handle(message.body) {
        case .success(.reply(let value)):
            guard let data = try? value.encoded() else { return (nil, WebBridgeError(.unavailable, "no reply").reply) }
            return (String(decoding: data, as: UTF8.self), nil)
        case .success(.haptic), .success(.close):
            return ("null", nil)
        case .failure(let error):
            return (nil, error.reply)
        }
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let target: WebNavigation.Target = action.targetFrame.map { $0.isMainFrame ? .mainFrame : .subframe } ?? .newWindow
        let kind: WebNavigation.Kind = action.navigationType == .backForward ? .backForward : .other
        switch WebNavigation.decide(action.request.url, target: target, kind: kind, app: app.id, current: webView.url, loaded: loaded,
                                    download: action.shouldPerformDownload) {
        case .loadDocument:
            loaded = true
            return .allow
        case .allow:
            return .allow
        case .openOutside, .cancel:
            return .cancel
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame else { return response.canShowMIMEType ? .allow : .cancel }
        return response.response.url?.scheme == WebAppDocument.scheme && response.canShowMIMEType ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        load?.resume()
        load = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        documentFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        documentFailed(error)
    }

    /// Cancellations are the probe's own policy decisions (a link, a reload) and leave the load as it is.
    private func documentFailed(_ error: any Error) {
        let error = error as NSError
        guard error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled, error.domain != "WebKitErrorDomain" || error.code != 102,
              let load else { return }
        self.load = nil
        load.resume(throwing: RenderProbeUnavailable(reason: "the page did not load: \(error.localizedDescription)"))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        fail(RenderProbeUnavailable(reason: "the web content process ended"))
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
}

/// The user content controller keeps its handlers alive; this keeps the page weak.
@MainActor
private final class ProbeReplyHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var page: RenderProbePage?

    init(_ page: RenderProbePage) {
        self.page = page
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let page else { return (nil, WebBridgeError(.unavailable, "the check ended").reply) }
        return await page.reply(to: message)
    }
}

/// The bridge script needs `orbitLog`; the probe's own collector already records errors with their message.
@MainActor
private final class IgnoredMessages: NSObject, WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}
}
