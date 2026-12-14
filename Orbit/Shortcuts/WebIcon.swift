import Foundation

/// A website's own icon for a web-link shortcut, found in the page's HTML on the site itself (no favicon service):
/// the largest `apple-touch-icon`, then `/apple-touch-icon.png`, then other icons. Icons smaller than
/// `minimumPixels` and SVGs are skipped.
enum WebIcon {
    /// Smaller icons look blurry on the launcher.
    static let minimumPixels = 64
    static let maxBytes = 1_000_000
    static let timeout: TimeInterval = 5
    static let maxRedirects = 3

    /// One `<link>` the page declares an icon with.
    struct Link: Equatable, Sendable {
        var url: URL
        var touch: Bool
        /// The largest side `sizes` names; nil when it names none.
        var size: Int?
    }

    /// The icon `<link>`s in the page, resolved against `base` (and the page's `<base href>`).
    static func links(in html: String, base: URL) -> [Link] {
        var base = base
        for tag in tags("base", in: html) {
            if let href = tag["href"], let url = URL(string: href, relativeTo: base)?.absoluteURL { base = url }
        }
        return tags("link", in: html).compactMap { tag in
            let rel = Set((tag["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace).map(String.init))
            let touch = !rel.isDisjoint(with: ["apple-touch-icon", "apple-touch-icon-precomposed"])
            guard touch || rel.contains("icon"), let href = tag["href"], !href.isEmpty,
                  let url = URL(string: href, relativeTo: base)?.absoluteURL, ["http", "https"].contains(url.scheme ?? ""),
                  !isSVG(url: url, type: tag["type"]) else { return nil }
            return Link(url: url, touch: touch, size: largestSize(tag["sizes"]))
        }
    }

    /// The URLs to try, best first: touch icons by size (unknown sizes count as 180), `/apple-touch-icon.png`, then
    /// other icons that are big enough or do not say, by size. Only `page`'s own site; each URL once.
    static func candidates(_ links: [Link], page: URL) -> [URL] {
        let touch = links.filter(\.touch).sorted { ($0.size ?? 180) > ($1.size ?? 180) }.map(\.url)
        let fallback = URL(string: "/apple-touch-icon.png", relativeTo: page)?.absoluteURL
        let icons = links.filter { !$0.touch && ($0.size ?? minimumPixels) >= minimumPixels }
            .sorted { ($0.size ?? 0) > ($1.size ?? 0) }.map(\.url)
        var seen = Set<URL>()
        return (touch + [fallback].compactMap { $0 } + icons).filter { sameSite($0, page) && seen.insert($0).inserted }
    }

    /// The host the cache keys a site's icon by: "www.github.com" and "github.com" share one.
    static func host(of url: URL) -> String? {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), var host = url.host()?.lowercased(),
              !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// The same site: one host, with or without `www.`, or a subdomain of the page's ("gist.github.com" for
    /// "github.com"). Never a parent domain, which may be shared ("github.io" for "someone.github.io").
    static func sameSite(_ url: URL, _ page: URL) -> Bool {
        guard let other = host(of: url), let site = host(of: page) else { return false }
        return other == site || other.hasSuffix("." + site)
    }

    /// Whether the page read so far ends with `</head>`, any case: the icon links come before it.
    static func endsHead(_ data: Data) -> Bool {
        let tail = data.suffix(7)
        return tail.count == 7 && String(decoding: tail, as: UTF8.self).lowercased() == "</head>"
    }

    private static func isSVG(url: URL, type: String?) -> Bool {
        type?.lowercased().contains("svg") == true || url.pathExtension.lowercased() == "svg"
    }

    /// "180x180" or "16x16 32x32" is 180 or 32; "any" or nothing is nil.
    static func largestSize(_ sizes: String?) -> Int? {
        sizes?.lowercased().split(whereSeparator: \.isWhitespace).compactMap { size in
            let sides = size.split(separator: "x").compactMap { Int($0) }
            return sides.count == 2 ? sides.max() : nil
        }.max()
    }

    /// The attributes of every `<name …>` tag, lowercased names, values unquoted. Enough for `<link>` and `<base>`.
    static func tags(_ name: String, in html: String) -> [[String: String]] {
        var result: [[String: String]] = []
        var rest = html[...]
        while let open = rest.range(of: "<" + name, options: .caseInsensitive) {
            rest = rest[open.upperBound...]
            guard let next = rest.first, next.isWhitespace || next == "/" || next == ">" else { continue }
            guard let close = rest.firstIndex(of: ">") else { break }
            result.append(attributes(String(rest[..<close])))
            rest = rest[close...]
        }
        return result
    }

    private static func attributes(_ text: String) -> [String: String] {
        var attributes: [String: String] = [:]
        var index = text.startIndex
        func skipSpaces() {
            while index < text.endIndex, text[index].isWhitespace || text[index] == "/" { index = text.index(after: index) }
        }
        while true {
            skipSpaces()
            guard index < text.endIndex else { break }
            let nameStart = index
            while index < text.endIndex, !text[index].isWhitespace, text[index] != "=", text[index] != "/" {
                index = text.index(after: index)
            }
            let name = text[nameStart..<index].lowercased()
            skipSpaces()
            var value = ""
            if index < text.endIndex, text[index] == "=" {
                index = text.index(after: index)
                while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
                if index < text.endIndex, text[index] == "\"" || text[index] == "'" {
                    let quote = text[index]
                    index = text.index(after: index)
                    let valueStart = index
                    while index < text.endIndex, text[index] != quote { index = text.index(after: index) }
                    value = String(text[valueStart..<index])
                    if index < text.endIndex { index = text.index(after: index) }
                } else {
                    let valueStart = index
                    while index < text.endIndex, !text[index].isWhitespace { index = text.index(after: index) }
                    value = String(text[valueStart..<index])
                }
            }
            if !name.isEmpty, attributes[name] == nil {
                attributes[name] = value.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces)
            }
        }
        return attributes
    }
}

/// Where a shortcut's real icon comes from, as the cache keys it.
enum Artwork: Hashable, Sendable {
    case appStore(Int)
    /// A website's icon, by `WebIcon.host(of:)`.
    case website(String)
}

extension AppShortcut {
    /// The real icon that shows instead of `icon`: the chosen or catalog App Store app's, else a web link's site icon.
    var artwork: Artwork? {
        if let id = appIconID { return .appStore(id) }
        guard showsAppIcon, case .url = target, let url, let host = WebIcon.host(of: url) else { return nil }
        return .website(host)
    }
}
