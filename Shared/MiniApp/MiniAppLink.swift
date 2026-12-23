import Foundation

/// A component's `link` (revision 2.6): a link, or an expression that computes one, such as
/// `"=calendarURL(calendar.next.start)"`. Only links with a scheme of `ActionCatalog.urlSchemes` open.
public enum MiniAppLink: Codable, Hashable, Sendable {
    case url(String)
    case computed(MiniAppExpression)

    public static let maxLength = 2000

    public init(string: String) {
        self = string.hasPrefix("=") ? .computed(MiniAppExpression(parsing: string)) : .url(string)
    }

    public var string: String {
        switch self {
        case .url(let url): url
        case .computed(let expression): expression.source
        }
    }

    /// The link to open with the given data, or nil when it computes no text or no allowed link.
    public func url(in context: DataContext) -> URL? {
        switch self {
        case .url(let text):
            return Self.allowed(text)
        case .computed(let expression):
            guard case .text(let text)? = expression.evaluate(in: context) else { return nil }
            return Self.allowed(text)
        }
    }

    /// The text as a link Orbit may open: at most `maxLength` characters, a scheme of `ActionCatalog.urlSchemes`
    /// and, for web links, a host.
    public static func allowed(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= maxLength, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              ActionCatalog.urlSchemes.contains(scheme) else { return nil }
        if scheme == "http" || scheme == "https", (url.host() ?? "").isEmpty { return nil }
        return url
    }

    public init(from decoder: any Decoder) throws {
        self.init(string: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

/// What a tap on one component of a widget does.
enum MiniAppTap: Hashable, Sendable {
    case open(URL)
    case completeReminder(id: String, due: Date?, completed: Bool)
}

extension MiniAppNode {
    func tap(in context: DataContext) -> MiniAppTap? {
        if let url = link?.url(in: context) { return .open(url) }
        guard case .text(let id)? = completeReminder?.evaluate(in: context), !id.isEmpty else { return nil }
        let row = context.reminderRow(id: id)
        return .completeReminder(id: id, due: row.due, completed: row.completed)
    }

    /// The link of the first drawn component that has one, for a widget that opens one link wherever it is tapped.
    public func firstLink(in context: DataContext) -> URL? {
        visibleNodes(in: context).lazy.compactMap { $0.node.link?.url(in: $0.context) }.first
    }
}

extension DataContext {
    /// `due` and `completed` of the query row with that `id`.
    fileprivate func reminderRow(id: String) -> (due: Date?, completed: Bool) {
        for (key, point) in snapshot.points where key.hasPrefix(MiniAppQueries.prefix) && key.hasSuffix(".id") && point.value == .text(id) {
            let row = key.dropLast(2)
            let due: Date? = if case .date(let due)? = value(for: row + "due") { due } else { nil }
            return (due, value(for: row + "completed") == .number(1))
        }
        return (nil, false)
    }
}

extension MiniAppWidgetFamily {
    /// Medium and larger widgets run the tapped component's `link` or `completeReminder`; a small widget opens one link
    /// wherever it is tapped (`MiniAppNode.firstLink`), and Lock Screen widgets only open Orbit.
    public var opensLinks: Bool {
        switch self {
        case .systemMedium, .systemLarge, .systemExtraLargePortrait: true
        default: false
        }
    }
}
