import Foundation

/// How Orbit loads a web app's page: Orbit's policy and look before any of the page's markup, and the
/// `window.orbit` bridge as a user script. The page may use the network over https.
enum WebAppDocument {
    /// The page's origin. Nothing is served from it: the scheme handler fails every request.
    static let scheme = "orbit-app"

    static func baseURL(for app: MiniAppManifest) -> URL {
        URL(string: "\(scheme)://\(app.id)/")!
    }

    /// The identifier of the app's own website data store (localStorage, IndexedDB, cookies, cache): the same for
    /// an app id on every launch, different between apps. Two FNV-1a 64-bit hashes of the id, as a version 8 UUID.
    static func dataStoreID(for app: MiniAppManifest) -> UUID {
        func fnv(_ seed: UInt64) -> UInt64 {
            var hash = seed
            for byte in "orbit-webapp:\(app.id)".utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
            return hash
        }
        var bytes = withUnsafeBytes(of: fnv(0xcbf29ce484222325).bigEndian, Array.init)
            + withUnsafeBytes(of: fnv(0x84222325cbf29ce4).bigEndian, Array.init)
        bytes[6] = bytes[6] & 0x0f | 0x80
        bytes[8] = bytes[8] & 0x3f | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// Open by default: the page may load scripts, styles, fonts, media and data over https (CDN libraries,
    /// APIs), plus inline code, `data:` and `blob:`. Plain http stays off (App Transport Security blocks it anyway).
    static let contentSecurityPolicy = [
        "default-src 'self' https: data: blob:", "script-src 'self' https: 'unsafe-inline' 'unsafe-eval' data: blob:",
        "style-src 'self' https: 'unsafe-inline' data: blob:", "img-src 'self' https: data: blob:",
        "font-src 'self' https: data:", "media-src 'self' https: data: blob:", "connect-src 'self' https: wss: data: blob:",
        "frame-src https: data: blob: about:", "worker-src 'self' https: data: blob:",
    ].joined(separator: "; ")

    /// The only viewport a page gets: device width, no zoom, edge to edge. `nativeScript` keeps it in place.
    static let viewport = "width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover"

    /// What makes a page feel like an app, not a website, whatever its own CSS says: no text inflation, tap
    /// highlight, long-press callout or drag, and selection only where the user types.
    static let systemStyle = """
    html{-webkit-text-size-adjust:100%!important;text-size-adjust:100%!important;touch-action:manipulation}\
    *,*::before,*::after{-webkit-tap-highlight-color:transparent!important;-webkit-touch-callout:none!important;\
    -webkit-user-select:none!important;user-select:none!important}img:not([draggable=true]),a:not([draggable=true]){-webkit-user-drag:none}\
    input,textarea,select,[contenteditable],[contenteditable] *{-webkit-user-select:text!important;\
    user-select:text!important;-webkit-touch-callout:default!important}
    """

    /// Always first: the policy, the fixed viewport and the native rules.
    static let head = """
    <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">\
    <meta name="viewport" content="\(viewport)">\
    <style id="orbit-system">\(systemStyle)</style>
    """

    /// Orbit's element defaults, before the page's own CSS; zero specificity so any page rule wins.
    /// `web.baseStyle: false` leaves them out.
    static let baseStyle = """
    <style id="orbit-base">:where(*,*::before,*::after){box-sizing:border-box}:where(html){background:transparent;color:var(--orbit-text);font-size:var(--orbit-font-size,17px)}\
    :where(body){margin:0;padding:calc(var(--orbit-safe-top,0px) + 12px) calc(var(--orbit-safe-right,0px) + 16px) \
    calc(var(--orbit-safe-bottom,0px) + 16px) calc(var(--orbit-safe-left,0px) + 16px)}\
    :where(a){color:var(--orbit-tint)}:where(button){font:inherit;color:var(--orbit-tint);background:var(--orbit-surface);\
    border:0;border-radius:var(--orbit-radius);padding:10px 14px}</style>
    """

    /// Orbit's component kit (docs/orbit.d.ts lists the classes), always present: the reset, the system font,
    /// fallback theme variables, safe-area helpers and list, card, button, input and checkbox styles in Orbit's
    /// look. Zero specificity, after the base style, so the page's own rules still win.
    static let kitCSS = """
    :where(.orbit-list,.orbit-row,.orbit-card,.orbit-button,.orbit-input,.orbit-checkbox){box-sizing:border-box}\
    :where(:root){--orbit-tint:#007aff;--orbit-bg:light-dark(#f2f2f7,#000);--orbit-surface:light-dark(#fff,#1c1c1e);\
    --orbit-text:light-dark(#000,#fff);--orbit-secondary:light-dark(#6c6c70,#98989f);--orbit-radius:12px;\
    --orbit-separator:color-mix(in srgb,var(--orbit-secondary) 28%,transparent);\
    --orbit-destructive:light-dark(#ff3b30,#ff453a);color-scheme:light dark;\
    font-family:-apple-system,system-ui,"SF Pro Text","Helvetica Neue",sans-serif;line-height:1.3}\
    :where(.orbit-safe){padding:var(--orbit-safe-top,0px) var(--orbit-safe-right,0px) var(--orbit-safe-bottom,0px) \
    var(--orbit-safe-left,0px)}\
    :where(.orbit-safe-top){padding-top:var(--orbit-safe-top,0px)}\
    :where(.orbit-safe-bottom){padding-bottom:var(--orbit-safe-bottom,0px)}\
    :where(.orbit-stack){display:flex;flex-direction:column;gap:16px}\
    :where(.orbit-title){font-size:2em;font-weight:700;letter-spacing:-0.02em;margin:4px 0 0}\
    :where(.orbit-section-header){font-size:0.8em;font-weight:500;text-transform:uppercase;letter-spacing:0.04em;\
    color:var(--orbit-secondary);margin:20px 16px 6px}\
    :where(.orbit-list){display:flex;flex-direction:column;background:var(--orbit-surface);\
    border-radius:var(--orbit-radius);overflow:hidden;margin:0;padding:0;list-style:none}\
    :where(.orbit-row){display:flex;align-items:center;gap:12px;min-height:44px;padding:11px 16px;width:100%;\
    margin:0;border:0;border-radius:0;background:transparent;color:inherit;font:inherit;text-align:left}\
    :where(.orbit-row+.orbit-row){box-shadow:inset 0 0.5px 0 var(--orbit-separator)}\
    :where(button.orbit-row:active,a.orbit-row:active,label.orbit-row:active){background:var(--orbit-separator)}\
    :where(a.orbit-row){text-decoration:none}\
    :where(.orbit-row-body){flex:1;min-width:0;display:flex;flex-direction:column;gap:2px}\
    :where(.orbit-row-title){overflow-wrap:anywhere}\
    :where(.orbit-row-detail){font-size:0.82em;color:var(--orbit-secondary)}\
    :where(.orbit-row-accessory){color:var(--orbit-secondary);font-size:0.9em;flex:none}\
    :where(.orbit-card){background:var(--orbit-surface);border-radius:var(--orbit-radius);padding:16px}\
    :where(.orbit-button){display:inline-flex;align-items:center;justify-content:center;gap:6px;min-height:44px;\
    padding:0 18px;border:0;border-radius:var(--orbit-radius);font:inherit;font-weight:600;\
    background:var(--orbit-tint);color:#fff;text-decoration:none;transition:opacity .15s}\
    :where(.orbit-button.secondary){background:var(--orbit-surface);color:var(--orbit-tint)}\
    :where(.orbit-button.destructive){background:var(--orbit-surface);color:var(--orbit-destructive)}\
    :where(.orbit-button:active){opacity:.6}:where(.orbit-button:disabled){opacity:.4}\
    :where(.orbit-input){display:block;width:100%;min-height:44px;padding:10px 14px;border:0;\
    border-radius:var(--orbit-radius);background:var(--orbit-surface);color:var(--orbit-text);font:inherit;font-size:max(16px,1em)}\
    :where(.orbit-input::placeholder){color:var(--orbit-secondary)}\
    :where(.orbit-input:focus){outline:2px solid var(--orbit-tint);outline-offset:-2px}\
    :where(.orbit-checkbox){-webkit-appearance:none;appearance:none;flex:none;width:24px;height:24px;margin:0;\
    border-radius:50%;border:2px solid var(--orbit-separator);background:transparent center/14px no-repeat;\
    transition:background-color .15s}\
    :where(.orbit-checkbox:checked){border-color:var(--orbit-tint);background-color:var(--orbit-tint);\
    background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 14 14'%3E%3Cpath \
    d='M2.5 7.5l3 3 6-7' fill='transparent' stroke='white' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E")}\
    :where(.orbit-empty){display:flex;flex-direction:column;align-items:center;gap:6px;padding:48px 24px;\
    text-align:center;color:var(--orbit-secondary)}\
    :where(.orbit-empty strong){color:var(--orbit-text);font-size:1.1em}\
    :where(.orbit-loading){color:var(--orbit-secondary);animation:orbit-pulse 1.2s ease-in-out infinite alternate}\
    @keyframes orbit-pulse{from{opacity:1}to{opacity:.4}}
    """

    static let kitStyle = "<style id=\"orbit-kit\">\(kitCSS)</style>"

    /// The user script that runs before the page: any viewport the page sets is overwritten with Orbit's, and
    /// pinch gestures are swallowed, so a page can neither zoom nor forget the rules.
    static let nativeScript = #"""
    (() => {
      "use strict";
      const content = "__ORBIT_VIEWPORT__";
      const fix = () => {
        for (const meta of document.querySelectorAll('meta[name="viewport" i]')) {
          if (meta.getAttribute("content") !== content) meta.setAttribute("content", content);
        }
      };
      const isMeta = (node) => node.nodeName === "META" || (node.nodeType === 1 && node.querySelector("meta") !== null);
      const touchesMeta = (record) => record.type === "attributes" ? record.target.nodeName === "META" : [...record.addedNodes].some(isMeta);
      new MutationObserver((records) => { if (records.some(touchesMeta)) fix(); })
        .observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ["content", "name"] });
      document.addEventListener("DOMContentLoaded", fix);
      for (const type of ["gesturestart", "gesturechange"]) document.addEventListener(type, (event) => event.preventDefault(), { passive: false });
    })();
    """#.replacingOccurrences(of: "__ORBIT_VIEWPORT__", with: viewport)

    /// The page with Orbit's head in front of everything but the doctype. A `<meta>` before `<html>` still lands
    /// in the head, so the policy applies before the page's first tag.
    static func prepare(_ web: MiniAppWeb) -> String {
        let inserted = head + (web.baseStyle == false ? "" : baseStyle) + kitStyle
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
        let haptics = (try? JSONValue.array(WebHaptic.allCases.map { .string($0.rawValue) }).encoded())
            .map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        return bridgeScript.replacingOccurrences(of: "__ORBIT_BOOT__", with: json).replacingOccurrences(of: "__ORBIT_HAPTICS__", with: haptics)
    }

    /// The JavaScript to run when reminders or calendars changed.
    static let dataChanged = #"window.dispatchEvent(new Event("orbit-data-changed"));"#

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
      const invalid = (message) => {
        const failure = new TypeError(message);
        failure.code = "invalid_params";
        return Promise.reject(failure);
      };
      const object = (value) => value && typeof value === "object" && !Array.isArray(value);
      const writes = (kind) => Object.freeze({
        create(fields) { return object(fields) ? call(`${kind}.create`, fields) : invalid(`orbit.${kind}.create takes an object`); },
        update(id, patch) {
          return typeof id === "string" && object(patch) ? call(`${kind}.update`, { id, patch }) : invalid(`orbit.${kind}.update takes (id, patch)`);
        },
        delete(id) { return typeof id === "string" ? call(`${kind}.delete`, { id }) : invalid(`orbit.${kind}.delete takes an id`); },
      });
      const reminders = writes("reminders"), calendar = writes("calendar");
      const haptics = __ORBIT_HAPTICS__;
      const orbit = Object.freeze({
        bridgeVersion: boot.bridgeVersion,
        app: Object.freeze(boot.app),
        get theme() { return theme; },
        data: Object.freeze({
          get(query) {
            if (!object(query) || typeof query.source !== "string") {
              return invalid("orbit.data.get takes {source: 'calendar' | 'reminders', …}");
            }
            return call("data.get", query);
          },
          subscribe(listener) {
            if (typeof listener !== "function") throw new TypeError("orbit.data.subscribe takes a function");
            const handler = () => { try { listener(); } catch (error) { setTimeout(() => { throw error; }); } };
            window.addEventListener("orbit-data-changed", handler);
            return () => window.removeEventListener("orbit-data-changed", handler);
          },
        }),
        reminders: Object.freeze({
          ...reminders,
          complete(id, done = true) {
            return typeof id === "string" ? call("reminders.update", { id, patch: { completed: done !== false } })
              : invalid("orbit.reminders.complete takes an id");
          },
        }),
        calendar,
        executor: Object.freeze({
          call(request) {
            return object(request) && typeof request.path === "string" ? call("executor.call", request)
              : invalid("orbit.executor.call takes {path, input}");
          },
          search(query = {}) { return object(query) ? call("executor.search", query) : invalid("orbit.executor.search takes an object"); },
          describe(request) {
            return object(request) && Array.isArray(request.paths) ? call("executor.describe", request)
              : invalid("orbit.executor.describe takes {paths}");
          },
        }),
        haptic(style = "success") {
          if (!haptics.includes(style)) throw new TypeError(`orbit.haptic takes one of ${haptics.join(", ")}`);
          call("haptic", { style }).catch(() => {});
        },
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
