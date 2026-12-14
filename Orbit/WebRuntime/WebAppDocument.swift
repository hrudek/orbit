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

    /// Always first: the policy, a fixed viewport and no selection callouts outside inputs.
    static let head = """
    <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">\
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
