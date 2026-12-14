import Foundation

/// How Orbit loads a web app's page: no network, Orbit's policy before any of the page's markup, and the
/// `window.orbit` bridge as a user script.
enum WebAppDocument {
    /// The page's origin. Nothing is served from it: the scheme handler fails every request.
    static let scheme = "orbit-app"

    static func baseURL(for app: MiniAppManifest) -> URL {
        URL(string: "\(scheme)://\(app.id)/")!
    }

    static let contentSecurityPolicy = [
        "default-src 'none'", "script-src 'unsafe-inline'", "style-src 'unsafe-inline'", "img-src data: blob:",
        "font-src data:", "media-src data: blob:", "connect-src 'none'", "frame-src 'none'", "worker-src 'none'",
        "base-uri 'none'", "form-action 'none'",
    ].joined(separator: "; ")

    /// WebKit content rules: block every load except the page itself, `data:`, `blob:` and `about:`.
    /// (Content rule filters have no alternation, so one exception per scheme.)
    static let contentRules: String = {
        let allowed = [scheme, "data", "blob", "about"].map {
            #"{"trigger":{"url-filter":"^\#($0):"},"action":{"type":"ignore-previous-rules"}}"#
        }
        return "[" + ([#"{"trigger":{"url-filter":".*"},"action":{"type":"block"}}"#] + allowed).joined(separator: ",") + "]"
    }()

    /// Always first: the policy, a fixed viewport and no selection callouts outside inputs.
    static let head = """
    <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">\
    <meta http-equiv="x-dns-prefetch-control" content="off">\
    <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">\
    <style id="orbit-system">html{-webkit-text-size-adjust:100%}\
    body{-webkit-user-select:none;user-select:none;-webkit-touch-callout:none}\
    input,textarea,[contenteditable]{-webkit-user-select:text;user-select:text}</style>
    """

    /// Orbit's look, before the page's own CSS; zero specificity so any page rule wins.
    static let baseStyle = """
    <style id="orbit-base">:where(html){color-scheme:light dark;background:transparent;color:var(--orbit-text);\
    font:-apple-system-body;font-family:system-ui,-apple-system,sans-serif;font-size:var(--orbit-font-size,17px)}\
    :where(body){margin:0;padding:calc(var(--orbit-safe-top,0px) + 12px) calc(var(--orbit-safe-right,0px) + 16px) \
    calc(var(--orbit-safe-bottom,0px) + 16px) calc(var(--orbit-safe-left,0px) + 16px)}\
    :where(a){color:var(--orbit-tint)}:where(button){font:inherit;color:var(--orbit-tint);background:var(--orbit-surface);\
    border:0;border-radius:var(--orbit-radius);padding:10px 14px}</style>
    """

    /// The page with Orbit's head in front of everything but the doctype. A `<meta>` before `<html>` still lands
    /// in the head, so the policy applies before the page's first tag.
    static func prepare(_ web: MiniAppWeb) -> String {
        let inserted = head + (web.baseStyle == false ? "" : baseStyle)
        let html = web.html
        let trimmed = html.drop { $0.isWhitespace }
        if trimmed.prefix(9).lowercased() == "<!doctype", let end = trimmed.firstIndex(of: ">") {
            let afterDoctype = html.index(after: end)
            return String(html[..<afterDoctype]) + inserted + String(html[afterDoctype...])
        }
        return "<!DOCTYPE html>" + inserted + html
    }

    /// The user script that defines `window.orbit` before the page runs. It carries only the app's name and the
    /// theme, never live data: data comes as structured replies.
    static func bootstrapScript(app: MiniAppManifest, theme: WebAppTheme) -> String {
        let boot = JSONValue.object([
            "app": .object(["id": .string(app.id), "name": .string(app.name), "tint": .string(theme.tint)]),
            "theme": theme.json,
            "bridgeVersion": .int(MiniAppWeb.currentBridgeVersion),
        ])
        let json = (try? boot.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return bridgeScript.replacingOccurrences(of: "__ORBIT_BOOT__", with: json)
    }

    /// Runs first in the page: removes WebRTC (it reaches the network past the CSP and the content rules,
    /// through STUN/TURN and DNS) there and in every frame's window, removes frames outright, and strips link hints
    /// that open connections (preconnect, dns-prefetch, prefetch, preload) when a script inserts them. WebKit
    /// does not run user scripts in a frame's first empty document, so the page locks each frame itself, synchronously
    /// whenever nodes are inserted.
    static let lockdownScript = #"""
    (() => {
      "use strict";
      // Everything the lockdown calls later is saved now, before the page can change a prototype.
      const apply = Reflect.apply, define = Object.defineProperty, describe = Object.getOwnPropertyDescriptor;
      const getter = (object, name) => describe(object, name).get;
      const windowLength = getter(window, "length");
      const nodeType = getter(Node.prototype, "nodeType"), localName = getter(Element.prototype, "localName");
      const listLength = getter(NodeList.prototype, "length"), listItem = NodeList.prototype.item;
      const query = Element.prototype.querySelectorAll, attribute = Element.prototype.getAttribute;
      const removeNode = Element.prototype.remove, documentElement = getter(Document.prototype, "documentElement");
      const addListener = EventTarget.prototype.addEventListener, test = RegExp.prototype.test;
      const seen = new WeakSet(), has = WeakSet.prototype.has, add = WeakSet.prototype.add;
      const rtc = ["RTCPeerConnection", "webkitRTCPeerConnection", "RTCDataChannel", "RTCSessionDescription",
        "RTCIceCandidate", "RTCRtpSender", "RTCRtpReceiver", "RTCRtpTransceiver", "RTCCertificate", "RTCDtlsTransport",
        "RTCIceTransport", "RTCSctpTransport", "RTCPeerConnectionIceEvent", "RTCDataChannelEvent", "RTCTrackEvent"];
      const frameSelector = "iframe,frame,object,embed";
      const frameTags = ["iframe", "frame", "object", "embed"];
      const hints = /\b(preconnect|dns-prefetch|prefetch|preload|modulepreload|prerender)\b/i;
      const refused = () => { throw new DOMException("Not available in Orbit", "NotSupportedError"); };
      const lock = (object, name, value) => {
        try { if (object) define(object, name, { value, writable: false, configurable: false, enumerable: false }); } catch (_) {}
      };

      const lockFrames = (win) => {
        let count = 0;
        try { count = apply(windowLength, win, []); } catch (_) {}
        for (let index = 0; index < count; index++) {
          try {
            const child = win[index];
            install(child);
            lockFrames(child);
          } catch (_) {}
        }
      };

      const each = (list, action) => {
        const count = apply(listLength, list, []);
        for (let index = count - 1; index >= 0; index--) action(apply(listItem, list, [index]));
      };

      // Removes frame elements and connection hints in the page's document, then locks every frame window left.
      const relock = () => {
        try {
          const root = apply(documentElement, document, []);
          if (root) {
            each(apply(query, root, [frameSelector]), (node) => apply(removeNode, node, []));
            each(apply(query, root, ["link"]), (link) => {
              if (apply(test, hints, [apply(attribute, link, ["rel"]) || ""])) apply(removeNode, link, []);
            });
          }
        } catch (_) {}
        lockFrames(window);
      };

      function install(win) {
        if (apply(has, seen, [win])) return;
        apply(add, seen, [win]);
        for (let index = 0; index < rtc.length; index++) lock(win, rtc[index], undefined);
        lock(win, "open", () => null);
        const frameTypes = ["HTMLIFrameElement", "HTMLFrameElement", "HTMLObjectElement", "HTMLEmbedElement"];
        const frameGetters = ["contentWindow", "contentDocument", "getSVGDocument"];
        for (let type = 0; type < frameTypes.length; type++) {
          const prototype = win[frameTypes[type]] && win[frameTypes[type]].prototype;
          for (let name = 0; name < frameGetters.length; name++) {
            try { if (prototype) define(prototype, frameGetters[name], { get: () => null, configurable: false }); } catch (_) {}
          }
        }
        lock(win.Element && win.Element.prototype, "attachShadow", refused);
        const htmlTypes = ["Element", "ShadowRoot", "Document"];
        for (let type = 0; type < htmlTypes.length; type++) {
          const prototype = win[htmlTypes[type]] && win[htmlTypes[type]].prototype;
          if (prototype && "setHTMLUnsafe" in prototype) lock(prototype, "setHTMLUnsafe", refused);
        }
        for (const name of ["createElement", "createElementNS"]) {
          const prototype = win.Document && win.Document.prototype;
          const create = prototype && prototype[name];
          if (typeof create !== "function") continue;
          lock(prototype, name, function (...args) {
            const tag = String(args[name === "createElementNS" ? 1 : 0]).toLowerCase();
            for (const frame of frameTags) if (tag === frame || tag.endsWith(":" + frame)) refused();
            return apply(create, this, args);
          });
        }
        // Insertion runs the guard before control returns to the page, whether or not DOMNodeInserted still fires.
        const after = (prototype, name) => {
          const original = prototype && prototype[name];
          if (typeof original !== "function") return;
          lock(prototype, name, function (...args) { const result = apply(original, this, args); relock(); return result; });
        };
        for (const name of ["appendChild", "insertBefore", "replaceChild"]) after(win.Node && win.Node.prototype, name);
        for (const type of ["Element", "DocumentFragment", "Document"]) {
          for (const name of ["append", "prepend", "after", "before", "replaceWith", "replaceChildren", "insertAdjacentElement",
            "insertAdjacentHTML", "write", "writeln"]) {
            after(win[type] && win[type].prototype, name);
          }
        }
        for (const name of ["innerHTML", "outerHTML"]) {
          try {
            const descriptor = describe(win.Element.prototype, name);
            define(win.Element.prototype, name, {
              get: descriptor.get,
              set: function (value) { apply(descriptor.set, this, [value]); relock(); },
              configurable: false,
            });
          } catch (_) {}
        }
        try { apply(addListener, win, ["DOMNodeInserted", relock, true]); } catch (_) {}
        try { apply(addListener, win.document, ["load", relock, true]); } catch (_) {}
        try {
          new win.MutationObserver(relock).observe(win.document, {
            childList: true, subtree: true, attributes: true, attributeFilter: ["rel", "href", "src"],
          });
        } catch (_) {}
      }

      install(window);
    })();
    """#

    /// The JavaScript to run when the theme changes.
    static func themeUpdate(_ theme: WebAppTheme) -> String {
        let json = (try? theme.json.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return "window.__orbitSetTheme && window.__orbitSetTheme(\(json));"
    }

    static let bridgeScript = #"""
    (() => {
      "use strict";
      const boot = __ORBIT_BOOT__;
      const handlers = window.webkit.messageHandlers;
      const bridge = handlers.orbit, log = handlers.orbitLog;
      const post = bridge.postMessage.bind(bridge), postLog = log.postMessage.bind(log);
      let theme = Object.freeze(boot.theme);
      const root = document.documentElement;
      const applyTheme = () => {
        for (const [name, value] of Object.entries(theme.css)) root.style.setProperty(name, value);
        root.style.colorScheme = theme.dark ? "dark" : "light";
      };
      applyTheme();
      Object.defineProperty(window, "__orbitSetTheme", { value: (next) => {
        theme = Object.freeze(next);
        applyTheme();
        window.dispatchEvent(new CustomEvent("orbit-theme", { detail: theme }));
      } });
      const call = (method, params) => post(JSON.stringify({ method, params })).then(
        (text) => JSON.parse(text),
        (error) => {
          const text = String(error && error.message || error);
          const split = text.indexOf(": ");
          const failure = new Error(split < 0 ? text : text.slice(split + 2));
          failure.code = split < 0 ? "unavailable" : text.slice(0, split);
          throw failure;
        });
      const where = (event) => ({ line: event.lineno || 0, column: event.colno || 0 });
      window.addEventListener("error", (event) => {
        try { postLog(JSON.stringify({ kind: "error", name: (event.error && event.error.name) || "Error", ...where(event) })); } catch (_) {}
      });
      window.addEventListener("unhandledrejection", (event) => {
        const name = event.reason && event.reason.name ? event.reason.name : typeof event.reason;
        try { postLog(JSON.stringify({ kind: "rejection", name, line: 0, column: 0 })); } catch (_) {}
      });
      const orbit = Object.freeze({
        bridgeVersion: boot.bridgeVersion,
        app: Object.freeze(boot.app),
        get theme() { return theme; },
        data: Object.freeze({
          get(query) {
            if (!query || typeof query !== "object" || typeof query.source !== "string") {
              const failure = new TypeError("orbit.data.get takes {source: 'calendar' | 'reminders'}");
              failure.code = "invalid_params";
              return Promise.reject(failure);
            }
            return call("data.get", { source: query.source });
          },
        }),
        close() { call("close", {}).catch(() => {}); },
      });
      Object.defineProperty(window, "orbit", { value: orbit, enumerable: true });
    })();
    """#
}

/// The theme a page gets as `orbit.theme` and as CSS variables (`--orbit-tint`, `--orbit-bg`, …).
struct WebAppTheme: Equatable {
    var dark: Bool
    /// CSS colors.
    var tint: String
    var background: String
    var surface: String
    var text: String
    var secondary: String
    var radius: Double
    var fontSize: Double
    /// The insets the page should keep clear (status bar, Orbit's floating bar, home indicator), in points.
    var safeArea: (top: Double, right: Double, bottom: Double, left: Double)

    static func == (lhs: WebAppTheme, rhs: WebAppTheme) -> Bool {
        lhs.json == rhs.json
    }

    var css: [String: String] {
        func px(_ value: Double) -> String { "\(Int(value.rounded()))px" }
        return [
            "--orbit-tint": tint, "--orbit-bg": background, "--orbit-surface": surface, "--orbit-text": text,
            "--orbit-secondary": secondary, "--orbit-radius": px(radius), "--orbit-font-size": px(fontSize),
            "--orbit-safe-top": px(safeArea.top), "--orbit-safe-right": px(safeArea.right),
            "--orbit-safe-bottom": px(safeArea.bottom), "--orbit-safe-left": px(safeArea.left),
        ]
    }

    var json: JSONValue {
        .object([
            "dark": .bool(dark),
            "tint": .string(tint),
            "colors": .object([
                "background": .string(background), "surface": .string(surface), "text": .string(text),
                "secondary": .string(secondary), "tint": .string(tint),
            ]),
            "radius": .double(radius),
            "fontSize": .double(fontSize),
            "css": .object(css.mapValues(JSONValue.string)),
        ])
    }
}

/// One JS error report from a page: kind, error name and position only, never its message, so no data reaches the log.
struct WebAppErrorReport: Equatable {
    var kind: String
    var name: String
    var line: Int
    var column: Int

    init?(_ body: Any?) {
        guard let text = body as? String, text.utf8.count <= 512, let value = try? JSONValue.decode(Data(text.utf8)),
              let kind = value["kind"]?.string, ["error", "rejection"].contains(kind) else { return nil }
        self.kind = kind
        let name = value["name"]?.string ?? "Error"
        self.name = name.count <= 40 && name.allSatisfy({ $0.isLetter || $0.isNumber }) ? name : "Error"
        line = max(0, min(value["line"]?.int ?? 0, 1_000_000))
        column = max(0, min(value["column"]?.int ?? 0, 1_000_000))
    }

    var logLine: String {
        kind == "error" ? "JS \(name) at \(line):\(column)" : "unhandled rejection (\(name))"
    }
}
