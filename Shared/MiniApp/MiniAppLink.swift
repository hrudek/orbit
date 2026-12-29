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
    /// The data right after a tap on that reminder, before EventKit is read again: its rows as `ReminderQuery` then has them.
    func settingReminder(_ id: String, completed: Bool) -> DataContext {
        var context = self
        for row in reminderRows(id: id) {
            func set(_ field: String, _ value: DataValue) {
                context.snapshot.points[row + field] = DataPoint(value, updatedAt: date)
            }
            set("completed", .number(completed ? 1 : 0))
            if completed { set("completedAt", .date(date)) } else { context.snapshot.points[row + "completedAt"] = nil }
            if case .date(let due)? = value(for: row + "due") {
                set("overdue", .number(!completed && isOverdue(due) ? 1 : 0))
            }
        }
        return context
    }

    /// A row does not tell whether its reminder has a time; one due at midnight counts as all-day.
    private func isOverdue(_ due: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let item = ReminderItem(title: "", due: due, dueHasTime: due != calendar.startOfDay(for: due), list: "")
        return item.overdueAt(calendar: calendar).map { $0 <= date } ?? false
    }

    /// The key prefixes, such as `query.todo.1.`, of the query rows with that `id`.
    private func reminderRows(id: String) -> [String] {
        snapshot.points.compactMap { key, point in
            key.hasPrefix(MiniAppQueries.prefix) && key.hasSuffix(".id") && point.value == .text(id) ? String(key.dropLast(2)) : nil
        }
    }

    /// `due` and `completed` of the query row with that `id`.
    fileprivate func reminderRow(id: String) -> (due: Date?, completed: Bool) {
        guard let row = reminderRows(id: id).first else { return (nil, false) }
        let due: Date? = if case .date(let due)? = value(for: row + "due") { due } else { nil }
        return (due, value(for: row + "completed") == .number(1))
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
