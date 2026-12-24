import Foundation

/// A reminder just completed by a tap in a widget. Its row stays for `visibleTime`, so that a second tap can undo it.
public struct ReminderCompletion: Codable, Hashable, Sendable {
    /// What brings a repeating reminder back: EventKit moves it to its next date and adds a completed copy.
    public struct Series: Codable, Hashable, Sendable {
        public var copyID: String
        /// Its schedule right after the completion, as EventKit saved it.
        public var moved: Schedule
        public var due: DateComponents?
        public var start: DateComponents?
        public var alarms: [Alarm]
        /// How many occurrences were left, for a series that ends after a number of them.
        public var occurrences: Int?
    }

    /// What an undo writes; it only runs while this is as the completion left it.
    public struct Schedule: Codable, Hashable, Sendable {
        public var due: Date?
        public var dueHasTime: Bool
        public var start: Date?
        /// EventKit returns these in any order.
        public var alarms: [Alarm]
        public var rules: [Rule]

        func isSame(as other: Schedule) -> Bool {
            func counts(_ alarms: [Alarm]) -> [Alarm: Int] { Dictionary(alarms.map { ($0, 1) }, uniquingKeysWith: +) }
            return due == other.due && dueHasTime == other.dueHasTime && start == other.start && rules == other.rules
                && counts(alarms) == counts(other.alarms)
        }
    }

    public struct Rule: Codable, Hashable, Sendable {
        /// EventKit's raw value.
        public var frequency: Int
        public var interval: Int
        public var weekdays: [Weekday] = []
        public var monthDays: [Int] = []
        public var months: [Int] = []
        public var weeks: [Int] = []
        public var yearDays: [Int] = []
        public var positions: [Int] = []
        public var occurrences: Int?
        public var end: Date?
    }

    public struct Weekday: Codable, Hashable, Sendable {
        public var day: Int
        public var week: Int
    }

    /// What tells an alarm from the others of its reminder.
    public struct Alarm: Codable, Hashable, Sendable {
        /// The time of an alarm at a fixed one; EventKit moves these along with the due date.
        public var date: Date?
        public var offset: TimeInterval
        public var place: Place?
    }

    public struct Place: Codable, Hashable, Sendable {
        public var title: String?
        public var latitude: Double?
        public var longitude: Double?
        public var radius: Double
        /// EventKit's raw value: arriving or leaving.
        public var proximity: Int
    }

    public static let visibleTime: TimeInterval = 5
    /// How long a finished timeline takes to be on screen.
    static let renderTime: TimeInterval = 1
    /// How long the widgets may take to show the completion before it is forgotten.
    static let reloadTime: TimeInterval = 10
    /// How long after `hiddenAt` a tap still counts: it reaches the intent a moment after the finger.
    static let tapDelay: TimeInterval = 1

    /// The reminder as it was before the tap.
    public var item: ReminderItem
    public var completedAt: Date
    /// When a widget first got a timeline with the completion.
    public var shownAt: Date?
    /// nil when the reminder itself is completed.
    public var series: Series?

    public init(item: ReminderItem, completedAt: Date, shownAt: Date? = nil, series: Series? = nil) {
        self.item = item
        self.completedAt = completedAt
        self.shownAt = shownAt
        self.series = series
    }

    public var hiddenAt: Date {
        (shownAt ?? completedAt.addingTimeInterval(Self.reloadTime)).addingTimeInterval(Self.renderTime + Self.visibleTime)
    }

    /// The copy of `item` that completing it added to `completed`; nil when there is none or more than one candidate.
    static func copy(of item: ReminderItem, in completed: [ReminderItem], earlier: Set<String?>) -> ReminderItem? {
        let candidates = completed.filter { !earlier.contains($0.id) && $0.title == item.title && $0.due == item.due }
        return candidates.count == 1 ? candidates[0] : nil
    }

    func matches(_ id: String?) -> Bool {
        id != nil && (id == item.id || id == series?.copyID)
    }

    func canUndo(at date: Date) -> Bool {
        date >= completedAt && date < hiddenAt.addingTimeInterval(Self.tapDelay)
    }
}

/// What a tap on a `completeReminder` component does.
enum ReminderTapEffect: Hashable, Sendable {
    case complete
    case undo(ReminderCompletion)
    case refresh

    /// `due` and `completed` are the tapped row's, `reminder` is the reminder as it is now.
    static func of(id: String, due: Date?, completed: Bool, reminder: ReminderItem?, recent: [ReminderCompletion], at date: Date) -> Self {
        if let completion = recent.last(where: { $0.matches(id) && $0.canUndo(at: date) }) {
            return ReminderData.isShown(due: completion.item.due, shown: due) ? .undo(completion) : .refresh
        }
        guard !completed, let reminder, reminder.completedAt == nil, ReminderData.isShown(due: reminder.due, shown: due) else { return .refresh }
        return .complete
    }
}

/// The recent completions, in the App Group. Every access drops the expired ones.
public final class ReminderCompletionStore: Sendable {
    public static let shared = ReminderCompletionStore(
        url: OrbitShared.containerURL.appending(path: "reminder-completions.json", directoryHint: .notDirectory))

    let url: URL
    private let lock = NSLock()

    public init(url: URL) {
        self.url = url
    }

    public func recent(at date: Date) throws -> [ReminderCompletion] {
        try update(at: date) { _ in }
    }

    public func add(_ completion: ReminderCompletion) throws {
        try update(at: completion.completedAt) { $0.append(completion) }
    }

    public func remove(_ completion: ReminderCompletion, at date: Date) throws {
        try update(at: date) { $0.removeAll { $0.item.id == completion.item.id } }
    }

    /// The recent completions for a timeline that is ready at `date`; the time of new ones starts now.
    public func show(at date: Date) throws -> [ReminderCompletion] {
        try update(at: date) { completions in
            for index in completions.indices where completions[index].shownAt == nil { completions[index].shownAt = date }
        }
    }

    /// The rows to keep for the queries of a widget or the Board; none while reminders cannot be read.
    public func shown(for queries: [ReminderQuery], reminders: [ReminderItem]?, at date: Date) -> [ReminderCompletion] {
        reminders == nil || queries.isEmpty ? [] : (try? show(at: date)) ?? []
    }

    @discardableResult
    private func update(at date: Date, _ change: (inout [ReminderCompletion]) -> Void) throws -> [ReminderCompletion] {
        try lock.withLock {
            let stored = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([ReminderCompletion].self, from: $0) } ?? []
            var completions = stored.filter { $0.canUndo(at: date) }
            change(&completions)
            if completions != stored {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(completions).write(to: url, options: .atomic)
            }
            return completions
        }
    }
}
