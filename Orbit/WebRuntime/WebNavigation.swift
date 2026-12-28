import Foundation

enum WebNavigation {
    enum Target {
        case mainFrame, subframe, newWindow
    }

    enum Kind {
        case link, backForward, reload, formSubmission, other
    }

    enum Decision: Equatable {
        case loadDocument
        case allow
        case openOutside
        case cancel
    }

    static func decide(_ url: URL?, target: Target, kind: Kind, fromMainFrame: Bool, app id: String, current: URL?, loaded: Bool,
                       download: Bool = false) -> Decision {
        if download { return .cancel }
        switch target {
        case .subframe:
            return url?.scheme?.lowercased() == WebAppDocument.scheme ? .cancel : .allow
        case .newWindow:
            return .openOutside
        case .mainFrame:
            let own = url?.scheme == WebAppDocument.scheme && url?.host == id
            if !loaded, kind == .other || kind == .reload, url?.scheme == WebAppDocument.scheme { return .loadDocument }
            if own, kind == .backForward { return .allow }
            // An embedded frame can click its own links without a tap.
            if own, !fromMainFrame { return .cancel }
            if own, kind == .link { return .allow }
            if own, kind == .other, let url, let current, url.fragment != nil,
               withoutFragment(url) == withoutFragment(current) {
                return .allow
            }
            return kind == .link ? .openOutside : .cancel
        }
    }

    static func withoutFragment(_ url: URL) -> String? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        return components?.string
    }
}
