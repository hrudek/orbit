import Foundation

/// Where a web app's page may navigate. The main frame loads Orbit's document once and never leaves it: a jump to
/// an anchor on the page and Back inside the page's own history stay, a tapped link or a new window opens outside
/// Orbit, anything else is cancelled. Frames inside the page load freely, except on Orbit's own scheme.
enum WebNavigation {
    enum Target {
        case mainFrame, subframe, newWindow
    }

    enum Kind {
        case link, backForward, reload, formSubmission, other
    }

    enum Decision: Equatable {
        /// The first load of Orbit's document.
        case loadDocument
        case allow
        case openOutside
        case cancel
    }

    static func decide(_ url: URL?, target: Target, kind: Kind, app id: String, current: URL?, loaded: Bool,
                       download: Bool = false) -> Decision {
        if download { return .cancel }
        switch target {
        case .subframe:
            return url?.scheme?.lowercased() == WebAppDocument.scheme ? .cancel : .allow
        case .newWindow:
            return .openOutside
        case .mainFrame:
            let own = url?.scheme == WebAppDocument.scheme && url?.host == id
            if !loaded, kind == .other, url?.scheme == WebAppDocument.scheme { return .loadDocument }
            if own, kind == .backForward { return .allow }
            if own, kind == .link || kind == .other, let url, let current, url.fragment != nil,
               withoutFragment(url) == withoutFragment(current) {
                return .allow
            }
            return kind == .link ? .openOutside : .cancel
        }
    }

    private static func withoutFragment(_ url: URL) -> String? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        return components?.string
    }
}
