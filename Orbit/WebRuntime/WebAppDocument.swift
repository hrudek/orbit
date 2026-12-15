import Foundation

/// How Orbit loads a web app's page: Orbit's policy and look before any of the page's markup, and the
/// `window.orbit` bridge as a user script. The page may use the network over https.
enum WebAppDocument {
    /// The page's origin. It serves only the installed package's public files (`WebAppResources`).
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

    /// Orbit's element defaults, before the page's own CSS; zero specificity so any page rule wins. Plain HTML
    /// (headings, top-level lists, buttons, fields, progress, details, dialog) already looks native with them.
    /// `web.baseStyle: false` leaves them out.
    static let baseCSS = """
    :where(*,*::before,*::after){box-sizing:border-box}\
    :where(html){background:transparent;color:var(--orbit-text);font-size:var(--orbit-font-size,17px);\
    accent-color:var(--orbit-tint)}\
    :where(body){margin:0;padding:calc(var(--orbit-safe-top,0px) + 12px) calc(var(--orbit-safe-right,0px) + 16px) \
    calc(var(--orbit-safe-bottom,0px) + 16px) calc(var(--orbit-safe-left,0px) + 16px)}\
    :where(a){color:var(--orbit-tint)}\
    :where(h1){font-size:2em;font-weight:700;letter-spacing:-0.02em;margin:0.1em 0 0.4em}\
    :where(h2){font-size:1.3em;font-weight:700;letter-spacing:-0.01em;margin:1.1em 0 0.4em}\
    :where(h3){font-size:1em;font-weight:600;margin:1em 0 0.3em}\
    :where(img,video){max-width:100%}:where(img:not([height]),video:not([height])){height:auto}\
    :where(hr){height:0.5px;margin:16px 0;border:0;background:var(--orbit-separator)}\
    :where(body,main,section,article,.orbit-page)>:where(ul:not([class]),ol:not([class])){margin:0 0 1em;padding:0;overflow:hidden;\
    background:var(--orbit-surface);border-radius:var(--orbit-radius)}\
    :where(body,main,section,article,.orbit-page)>:where(ul:not([class])){list-style:none}\
    :where(body,main,section,article,.orbit-page)>:where(ol:not([class])){list-style:decimal inside}\
    :where(body,main,section,article,.orbit-page)>:where(ul:not([class]),ol:not([class]))>:where(li){min-height:44px;padding:11px 16px}\
    :where(body,main,section,article,.orbit-page)>:where(ul:not([class]),ol:not([class]))>:where(li+li){box-shadow:inset 0 0.5px 0 var(--orbit-separator)}\
    :where(button){padding:11px 14px;border:0;border-radius:var(--orbit-radius);font:inherit;\
    color:var(--orbit-tint);background:var(--orbit-surface);transition:opacity .15s}\
    :where(button:active){opacity:.6}:where(button:disabled){opacity:.4}\
    :where(:focus-visible){outline:2px solid var(--orbit-tint);outline-offset:2px}\
    :where(input:not([type=checkbox],[type=radio],[type=range],[type=color],[type=file],[type=hidden],[type=button],\
    [type=submit],[type=reset],[type=image]),select,textarea){-webkit-appearance:none;appearance:none;\
    max-width:100%;padding:11px 14px;border:0;border-radius:var(--orbit-radius);\
    background-color:var(--orbit-surface);color:var(--orbit-text);font:inherit;font-size:max(16px,1em)}\
    :where(body,main,section,article,form,fieldset,.orbit-page,.orbit-stack,.orbit-card)>:where(input:not([size],\
    [type=checkbox],[type=radio],[type=color],[type=file],[type=hidden],[type=button],[type=submit],[type=reset],\
    [type=image]),select,textarea:not([cols])):where(:not(:has(+button,+input[type=submit],+input[type=button]))){\
    display:block;width:100%}\
    :where(body,main,section,article,form,fieldset,.orbit-page,.orbit-card)>:where(input,select,textarea)+\
    :where(input,select,textarea){margin-top:12px}\
    :where(.orbit-card) :where(input:not([type=checkbox],[type=radio],[type=range],[type=color],[type=file],\
    [type=hidden],[type=button],[type=submit],[type=reset],[type=image]),select,textarea){background-color:var(--orbit-bg)}\
    :where(input:focus-visible,select:focus-visible,textarea:focus-visible){outline-offset:-2px}\
    :where(input,textarea)::placeholder{color:var(--orbit-secondary)}\
    :where(input)::-webkit-date-and-time-value{text-align:left}\
    :where(select){padding-right:36px;background-repeat:no-repeat;background-position:right 14px center;\
    background-size:10px 16px;background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' \
    viewBox='0 0 10 16' fill='transparent' stroke='%238e8e93' stroke-width='1.8' stroke-linecap='round' \
    stroke-linejoin='round'%3E%3Cpath d='M2 6l3-3 3 3M2 10l3 3 3-3'/%3E%3C/svg%3E")}\
    :where(textarea){resize:vertical;line-height:1.35}\
    :where(input[type=range]){margin:0}\
    :where(progress){-webkit-appearance:none;appearance:none;display:block;width:100%;height:4px;border:0;\
    border-radius:2px;overflow:hidden;background:var(--orbit-fill)}\
    :where(progress)::-webkit-progress-bar{background:var(--orbit-fill)}\
    :where(progress)::-webkit-progress-value{background:var(--orbit-tint);border-radius:2px}\
    :where(details:not([class])){margin:0 0 1em;padding:0 16px;background:var(--orbit-surface);border-radius:var(--orbit-radius)}\
    :where(details:not([class])[open]){padding-bottom:12px}\
    :where(details:not([class])>summary:not([class])){min-height:44px;padding:11px 0;font-weight:500}\
    :where(details:not([class])>summary:not([class]))::marker{color:var(--orbit-secondary)}\
    :where(details:not([class])>summary:not([class]))::-webkit-details-marker{color:var(--orbit-secondary)}\
    :where(dialog){width:min(calc(100% - 32px),30rem);max-height:calc(100% - var(--orbit-safe-top,0px) - \
    var(--orbit-safe-bottom,0px) - 32px);padding:20px;border:0;border-radius:calc(var(--orbit-radius) + 6px);\
    background:var(--orbit-surface);color:var(--orbit-text);box-shadow:0 10px 40px rgba(0,0,0,.25)}\
    :where(dialog)::backdrop{background:rgba(0,0,0,.35)}
    """

    static let baseStyle = "<style id=\"orbit-base\">\(baseCSS)</style>"

    /// Orbit's component kit (docs/orbit.d.ts lists the classes), always present: the system font, fallback theme
    /// variables, safe-area helpers, layout helpers that adapt to the available width, and lists, cards, buttons,
    /// fields, switches, segmented controls, stats, badges and sheets in Orbit's look. Zero specificity, after the
    /// base style, so the page's own rules still win. Text sizes and layout widths are in em/rem, so they follow
    /// Dynamic Type.
    static let kitCSS = """
    :where(.orbit-list,.orbit-row,.orbit-card,.orbit-button,.orbit-input,.orbit-checkbox,.orbit-switch,\
    .orbit-segmented,.orbit-search,.orbit-stat,.orbit-page){box-sizing:border-box}\
    :where(:root){--orbit-tint:#007aff;--orbit-bg:light-dark(#f2f2f7,#000);--orbit-surface:light-dark(#fff,#1c1c1e);\
    --orbit-text:light-dark(#000,#fff);--orbit-secondary:light-dark(#6c6c70,#98989f);--orbit-radius:12px;\
    --orbit-separator:color-mix(in srgb,var(--orbit-secondary) 28%,transparent);\
    --orbit-fill:color-mix(in srgb,var(--orbit-secondary) 16%,transparent);\
    --orbit-destructive:light-dark(#ff3b30,#ff453a);--orbit-content-width:100vw;color-scheme:light dark;\
    font-family:-apple-system,system-ui,"SF Pro Text","Helvetica Neue",sans-serif;line-height:1.3}\
    :where(.orbit-safe){padding:var(--orbit-safe-top,0px) var(--orbit-safe-right,0px) var(--orbit-safe-bottom,0px) \
    var(--orbit-safe-left,0px)}\
    :where(.orbit-safe-top){padding-top:var(--orbit-safe-top,0px)}\
    :where(.orbit-safe-bottom){padding-bottom:var(--orbit-safe-bottom,0px)}\
    :where(.orbit-page){width:100%;max-width:42rem;margin-inline:auto;container-type:inline-size}\
    :where(.orbit-page.wide){max-width:72rem}\
    :where(.orbit-columns){display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,17rem),1fr));gap:16px;\
    align-items:start}\
    :where(.orbit-split){display:grid;gap:16px;align-items:start}\
    @container (min-width:40rem){:where(.orbit-split){grid-template-columns:minmax(16rem,2fr) 3fr}}\
    :where(.orbit-stack){display:flex;flex-direction:column;gap:16px}\
    :where(.orbit-title){font-size:2em;font-weight:700;letter-spacing:-0.02em;margin:4px 0 0}\
    :where(.orbit-section-header){font-size:max(13px,0.8em);font-weight:500;text-transform:uppercase;letter-spacing:0.04em;\
    color:var(--orbit-secondary);margin:20px 16px 6px}\
    :where(.orbit-section-footer){font-size:0.8em;color:var(--orbit-secondary);margin:6px 16px 20px}\
    :where(.orbit-list){display:flex;flex-direction:column;background:var(--orbit-surface);\
    border-radius:var(--orbit-radius);overflow:hidden;margin:0;padding:0;list-style:none}\
    :where(.orbit-row){display:flex;align-items:center;gap:12px;min-height:44px;padding:11px 16px;width:100%;\
    margin:0;border:0;border-radius:0;background:transparent;color:inherit;font:inherit;text-align:left}\
    :where(.orbit-row+.orbit-row){box-shadow:inset 0 0.5px 0 var(--orbit-separator)}\
    :where(button.orbit-row:active,a.orbit-row:active,label.orbit-row:active){background:var(--orbit-separator);opacity:1}\
    :where(a.orbit-row){text-decoration:none}\
    :where(.orbit-row-body){flex:1;min-width:0;display:flex;flex-direction:column;gap:2px}\
    :where(.orbit-row-title){overflow-wrap:anywhere}\
    :where(.orbit-row-detail){font-size:0.82em;color:var(--orbit-secondary)}\
    :where(.orbit-row-accessory){color:var(--orbit-secondary);font-size:0.9em;flex:none}\
    :where(.orbit-chevron){flex:none;color:var(--orbit-secondary)}\
    :where(.orbit-chevron)::after{content:"";display:inline-block;width:0.5em;height:0.5em;margin-left:0.4em;\
    border:solid currentColor;border-width:2px 2px 0 0;opacity:.6;transform:rotate(45deg);vertical-align:0.1em}\
    :where(.orbit-card){background:var(--orbit-surface);border-radius:var(--orbit-radius);padding:16px}\
    :where(.orbit-button){display:inline-flex;align-items:center;justify-content:center;gap:6px;min-height:44px;\
    padding:0 18px;border:0;border-radius:var(--orbit-radius);font:inherit;font-weight:600;\
    background:var(--orbit-tint);color:#fff;text-decoration:none;transition:opacity .15s}\
    :where(.orbit-button.secondary){background:var(--orbit-surface);color:var(--orbit-tint)}\
    :where(.orbit-button.destructive){background:var(--orbit-surface);color:var(--orbit-destructive)}\
    :where(.orbit-button:active){opacity:.6}:where(.orbit-button:disabled){opacity:.4}\
    :where(.orbit-button:focus-visible,.orbit-stat:focus-visible,.orbit-switch:focus-visible,\
    .orbit-checkbox:focus-visible,.orbit-card:focus-visible){\
    outline:2px solid var(--orbit-tint);outline-offset:2px}\
    :where(.orbit-row:focus-visible,.orbit-segmented>:focus-visible){outline:2px solid var(--orbit-tint);outline-offset:-2px}\
    :where(.orbit-input){display:block;width:100%;min-height:44px;padding:10px 14px;border:0;\
    border-radius:var(--orbit-radius);background:var(--orbit-surface);color:var(--orbit-text);font:inherit;font-size:max(16px,1em)}\
    :where(.orbit-input)::placeholder{color:var(--orbit-secondary)}\
    :where(.orbit-card .orbit-input){background:var(--orbit-bg)}\
    :where(.orbit-input:focus){outline:2px solid var(--orbit-tint);outline-offset:-2px}\
    :where(.orbit-search){-webkit-appearance:none;appearance:none;display:block;width:100%;min-height:44px;\
    padding:10px 14px 10px 2.4em;border:0;border-radius:999px;color:var(--orbit-text);font:inherit;font-size:max(16px,1em);\
    background:var(--orbit-fill) no-repeat 0.85em center/1.1em;background-image:url("data:image/svg+xml,%3Csvg \
    xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' fill='transparent' stroke='%238e8e93' stroke-width='2' \
    stroke-linecap='round'%3E%3Ccircle cx='7' cy='7' r='5'/%3E%3Cpath d='M11 11l3.5 3.5'/%3E%3C/svg%3E")}\
    :where(.orbit-search)::placeholder{color:var(--orbit-secondary)}\
    :where(.orbit-search)::-webkit-search-decoration{display:none}\
    :where(.orbit-search:focus){outline:2px solid var(--orbit-tint);outline-offset:-2px}\
    :where(.orbit-checkbox){-webkit-appearance:none;appearance:none;flex:none;width:24px;height:24px;margin:0;\
    border-radius:50%;border:2px solid var(--orbit-separator);background:transparent center/14px no-repeat;\
    transition:background-color .15s}\
    :where(.orbit-checkbox:checked){border-color:var(--orbit-tint);background-color:var(--orbit-tint);\
    background-image:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 14 14'%3E%3Cpath \
    d='M2.5 7.5l3 3 6-7' fill='transparent' stroke='white' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E")}\
    :where(.orbit-switch){-webkit-appearance:none;appearance:none;flex:none;width:51px;height:31px;margin:0;\
    border:0;border-radius:16px;background:light-dark(#e9e9ea,#39393d) no-repeat left center/31px 31px;\
    background-image:radial-gradient(circle,#fff 0 12.5px,rgba(0,0,0,.14) 13px,transparent 15px);\
    transition:background-color .2s,background-position .2s}\
    :where(.orbit-switch:checked){background-color:light-dark(#34c759,#30d158);background-position:right center}\
    :where(.orbit-switch:disabled){opacity:.4}\
    :where(.orbit-segmented){display:flex;gap:2px;padding:2px;border-radius:999px;background:var(--orbit-fill)}\
    :where(.orbit-segmented>*){position:relative;flex:1 1 0;min-width:0;display:flex;align-items:center;\
    justify-content:center;min-height:44px;margin:0;padding:0 12px;border:0;border-radius:999px;background:transparent;\
    color:var(--orbit-text);font:inherit;font-size:0.9em;font-weight:500;text-align:center;opacity:1;\
    transition:background-color .2s}\
    :where(.orbit-segmented input){position:absolute;width:0;height:0;margin:0;opacity:0;pointer-events:none}\
    :where(.orbit-segmented>:is([aria-pressed=true],[aria-selected=true],[aria-checked=true],.selected,:has(input:checked))){\
    background:light-dark(#fff,#636366);box-shadow:0 1px 4px rgba(0,0,0,.12);font-weight:600}\
    :where(.orbit-segmented>:active){opacity:.6}\
    :where(.orbit-grid){display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,9.5rem),1fr));gap:12px}\
    :where(.orbit-stat){display:flex;flex-direction:column;gap:4px;min-width:0;padding:14px 16px;border:0;\
    border-radius:var(--orbit-radius);background:var(--orbit-surface);color:inherit;font:inherit;text-align:left;\
    text-decoration:none}\
    :where(.orbit-stat-value){font-size:1.75em;font-weight:700;line-height:1.1;font-variant-numeric:tabular-nums;\
    overflow-wrap:anywhere}\
    :where(.orbit-stat-label){font-size:0.82em;font-weight:500;color:var(--orbit-secondary)}\
    :where(button.orbit-stat:active,a.orbit-stat:active,button.orbit-card:active,a.orbit-card:active){opacity:.6}\
    :where(.orbit-badge){display:inline-flex;align-items:center;justify-content:center;flex:none;min-width:1.6em;\
    height:1.6em;padding:0 0.5em;border-radius:999px;background:var(--orbit-tint);color:#fff;font-size:max(13px,0.8em);\
    font-weight:600;line-height:1;font-variant-numeric:tabular-nums}\
    :where(.orbit-badge.secondary){background:var(--orbit-fill);color:var(--orbit-secondary)}\
    :where(.orbit-badge.destructive){background:var(--orbit-destructive)}\
    :where(dialog.orbit-sheet){width:auto;max-width:none;max-height:calc(100% - var(--orbit-safe-top,0px) - 12px);\
    margin:auto max(var(--orbit-safe-right,0px),calc((100% - 40rem)/2)) 0 max(var(--orbit-safe-left,0px),calc((100% - 40rem)/2));\
    padding:20px 16px calc(var(--orbit-safe-bottom,0px) + 20px);border:0;\
    border-radius:calc(var(--orbit-radius) + 10px) calc(var(--orbit-radius) + 10px) 0 0;\
    background:var(--orbit-surface);color:var(--orbit-text)}\
    :where(dialog.orbit-sheet[open]){animation:orbit-sheet-in .3s cubic-bezier(.2,.8,.2,1)}\
    :where(.orbit-empty){display:flex;flex-direction:column;align-items:center;gap:6px;padding:48px 24px;\
    text-align:center;color:var(--orbit-secondary)}\
    :where(.orbit-empty strong){color:var(--orbit-text);font-size:1.1em}\
    :where(.orbit-loading){color:var(--orbit-secondary);animation:orbit-pulse 1.2s ease-in-out infinite alternate}\
    @keyframes orbit-pulse{from{opacity:1}to{opacity:.4}}\
    @keyframes orbit-sheet-in{from{transform:translateY(100%)}}\
    @media (prefers-reduced-motion:reduce){:where(*),:where(*)::before,:where(*)::after{transition:none;animation:none}}\
    :where([hidden]:not([hidden=until-found])){display:none}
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

    /// Content at least this wide (CSS px between the safe-area insets) gets `orbit-wide` on `<html>`.
    static let wideContentWidth = 600

    /// The user script, after the bridge, that keeps `--orbit-content-width` (the width between the left and right
    /// safe-area insets) and the `orbit-wide` class on `<html>` in step with the page on rotate, fold and theme changes.
    static let layoutScript = #"""
    (() => {
      "use strict";
      const root = document.documentElement;
      const inset = (name) => parseFloat(getComputedStyle(root).getPropertyValue(name)) || 0;
      const update = () => {
        const width = Math.max(0, Math.round(root.clientWidth - inset("--orbit-safe-left") - inset("--orbit-safe-right")));
        root.style.setProperty("--orbit-content-width", width + "px");
        // A class set while the parser has not reached <html> would replace the page's own class attribute.
        if (document.readyState !== "loading") root.classList.toggle("orbit-wide", width >= __ORBIT_WIDE__);
      };
      update();
      for (const type of ["DOMContentLoaded", "resize", "orbit-theme"]) window.addEventListener(type, update);
    })();
    """#.replacingOccurrences(of: "__ORBIT_WIDE__", with: String(wideContentWidth))

    /// The page with Orbit's head in front of everything but the doctype. A `<meta>` before `<html>` still lands
    /// in the head, so the policy applies before the page's first tag. `extraHead` goes in front of Orbit's head.
    static func prepare(_ web: MiniAppWeb, extraHead: String = "") -> String {
        let inserted = extraHead + head + (web.baseStyle == false ? "" : baseStyle) + kitStyle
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
              return invalid("orbit.data.get takes {source: 'calendar' | 'reminders' | 'health', …}");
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
        health: Object.freeze({
          requestAccess() { return call("health.requestAccess", {}); },
        }),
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

    /// The right inset a page keeps clear: on the iPhone Duo's inner display the system column, which the safe
    /// area does not always report (in landscape it reads 0), so whichever is wider; elsewhere the safe area.
    static func rightInset(safeArea trailing: Double, systemColumn: Double) -> Double {
        max(trailing, systemColumn)
    }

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
