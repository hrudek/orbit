import EventKit
import Foundation

/// Reminders and calendar for web apps, straight from EventKit. Asks for full access the first time a page
/// needs it. Repeating events change one occurrence at a time. EKEventStore is thread-safe.
final class WebEventKitSystem: WebSystem, @unchecked Sendable {
    static let shared = WebEventKitSystem()

    private let store: EKEventStore

    init(store: EKEventStore = EKEventStore()) {
        self.store = store
    }

    private func access(_ type: EKEntityType) async throws {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess:
            return
        case .notDetermined, .writeOnly:
            let granted = (try? await (type == .event ? store.requestFullAccessToEvents() : store.requestFullAccessToReminders())) ?? false
            if granted { return }
        default:
            break
        }
        let name = type == .event ? "Calendars" : "Reminders"
        throw WebBridgeError(.permissionDenied, "Orbit has no access to \(name): allow it in Settings › Apps › Orbit › \(name)")
    }

    private func calendars(_ type: EKEntityType, named name: String?) throws -> [EKCalendar]? {
        guard let name else { return nil }
        let matches = store.calendars(for: type).filter {
            $0.title.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        guard !matches.isEmpty else { throw WebBridgeError(.notFound, type == .event ? "no calendar with that name" : "no reminder list with that name") }
        return matches
    }

    private func writable(_ type: EKEntityType, named name: String?) throws -> EKCalendar {
        let calendar = try calendars(type, named: name)?.first
            ?? (type == .event ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders())
        guard let calendar else { throw WebBridgeError(.unavailable, type == .event ? "there is no calendar" : "there is no reminder list") }
        guard calendar.allowsContentModifications else { throw WebBridgeError(.permissionDenied, "that calendar is read-only") }
        return calendar
    }

    private func lists(_ type: EKEntityType) -> [WebList] {
        let fallback = type == .event ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders()
        return store.calendars(for: type).map {
            WebList(title: $0.title, color: $0.cgColor.flatMap(EventKitReader.hex), isDefault: $0.calendarIdentifier == fallback?.calendarIdentifier)
        }
    }

    private func save(_ body: () throws -> Void) throws {
        do {
            try body()
        } catch {
            throw WebBridgeError(.unavailable, "saving failed")
        }
    }

    // MARK: Reminders

    func reminders(includeCompleted: Bool, list: String?) async throws -> [WebReminder] {
        try await access(.reminder)
        let lists = try calendars(.reminder, named: list)
        let predicate = includeCompleted
            ? store.predicateForReminders(in: lists)
            : store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: lists)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: (reminders ?? []).map(Self.item))
            }
        }
    }

    func reminderLists() async throws -> [WebList] {
        try await access(.reminder)
        return lists(.reminder)
    }

    private func find(reminder id: String) throws -> EKReminder {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw WebBridgeError(.notFound, "no reminder with that id")
        }
        return reminder
    }

    func reminder(id: String) async throws -> WebReminder {
        try await access(.reminder)
        return Self.item(try find(reminder: id))
    }

    func createReminder(_ change: WebReminderChange) async throws -> WebReminder {
        try await access(.reminder)
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = try writable(.reminder, named: change.list)
        try apply(change, to: reminder)
        try save { try store.save(reminder, commit: true) }
        return Self.item(reminder)
    }

    func updateReminder(id: String, _ change: WebReminderChange) async throws -> WebReminder {
        try await access(.reminder)
        let reminder = try find(reminder: id)
        try apply(change, to: reminder)
        try save { try store.save(reminder, commit: true) }
        return Self.item(reminder)
    }

    func deleteReminder(id: String) async throws {
        try await access(.reminder)
        let reminder = try find(reminder: id)
        try save { try store.remove(reminder, commit: true) }
    }

    private func apply(_ change: WebReminderChange, to reminder: EKReminder) throws {
        if let title = change.title { reminder.title = title }
        switch change.notes {
        case .keep: break
        case .clear: reminder.notes = nil
        case .set(let notes): reminder.notes = notes
        }
        switch change.due {
        case .keep:
            break
        case .clear:
            reminder.dueDateComponents = nil
            reminder.alarms?.forEach(reminder.removeAlarm)
        case .set(let due):
            let fields: Set<Calendar.Component> = due.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            var components = Calendar.current.dateComponents(fields, from: due.date)
            if due.hasTime { components.timeZone = .current }
            reminder.dueDateComponents = components
            reminder.alarms?.forEach(reminder.removeAlarm)
            if due.hasTime { reminder.addAlarm(EKAlarm(absoluteDate: due.date)) }
        }
        if let list = change.list { reminder.calendar = try writable(.reminder, named: list) }
        if let priority = change.priority { reminder.priority = priority }
        if let completed = change.completed { reminder.isCompleted = completed }
    }

    static func item(_ reminder: EKReminder) -> WebReminder {
        let components = reminder.dueDateComponents
        let due = components.flatMap { ($0.calendar ?? .current).date(from: $0) }
        return WebReminder(
            id: reminder.calendarItemIdentifier, title: reminder.title ?? "", notes: reminder.notes,
            due: due.map { WebDue(date: $0, hasTime: components?.hour != nil) }, priority: reminder.priority,
            list: reminder.calendar?.title ?? "", color: reminder.calendar?.cgColor.flatMap(EventKitReader.hex),
            completed: reminder.isCompleted, completedAt: reminder.completionDate)
    }

    // MARK: Calendar

    func events(from: Date, to: Date, calendar: String?) async throws -> [WebEvent] {
        try await access(.event)
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: try calendars(.event, named: calendar))
        return store.events(matching: predicate).map(Self.item)
    }

    func calendars() async throws -> [WebList] {
        try await access(.event)
        return lists(.event)
    }

    /// The occurrence a `WebEventID` names. A stale id of a repeating event is not found, so a write never hits
    /// another occurrence; a single event is still found after it moved.
    private func find(event id: String) throws -> EKEvent {
        guard let parsed = WebEventID.parse(id) else { throw WebBridgeError(.notFound, "no event with that id") }
        let identifier = parsed.identifier, start = parsed.start
        let predicate = store.predicateForEvents(withStart: start.addingTimeInterval(-1), end: start.addingTimeInterval(1), calendars: nil)
        if let match = store.events(matching: predicate).first(where: {
            $0.eventIdentifier == identifier && Int($0.startDate.timeIntervalSince1970) == Int(start.timeIntervalSince1970)
        }) {
            return match
        }
        if let event = store.event(withIdentifier: identifier), !event.hasRecurrenceRules { return event }
        throw WebBridgeError(.notFound, "no event with that id")
    }

    func event(id: String) async throws -> WebEvent {
        try await access(.event)
        return Self.item(try find(event: id))
    }

    func createEvent(_ change: WebEventChange) async throws -> WebEvent {
        try await access(.event)
        let event = EKEvent(eventStore: store)
        event.calendar = try writable(.event, named: change.calendar)
        try apply(change, to: event, creating: true)
        try save { try store.save(event, span: .thisEvent, commit: true) }
        return Self.item(event)
    }

    func updateEvent(id: String, _ change: WebEventChange) async throws -> WebEvent {
        try await access(.event)
        let event = try find(event: id)
        guard event.calendar?.allowsContentModifications != false else { throw WebBridgeError(.permissionDenied, "that calendar is read-only") }
        try apply(change, to: event, creating: false)
        try save { try store.save(event, span: .thisEvent, commit: true) }
        return Self.item(event)
    }

    func deleteEvent(id: String) async throws {
        try await access(.event)
        let event = try find(event: id)
        guard event.calendar?.allowsContentModifications != false else { throw WebBridgeError(.permissionDenied, "that calendar is read-only") }
        try save { try store.remove(event, span: .thisEvent, commit: true) }
    }

    private func apply(_ change: WebEventChange, to event: EKEvent, creating: Bool) throws {
        if let title = change.title { event.title = title }
        if let allDay = change.allDay { event.isAllDay = allDay }
        let duration = creating ? (event.isAllDay ? 86_400 : 3_600) : event.endDate.timeIntervalSince(event.startDate)
        if let start = change.start {
            event.startDate = start
            if change.end == nil { event.endDate = start.addingTimeInterval(max(duration, 0)) }
        }
        if let end = change.end { event.endDate = end }
        guard event.endDate >= event.startDate else { throw WebBridgeError(.invalidParams, "end is before start") }
        switch change.location {
        case .keep: break
        case .clear: event.location = nil
        case .set(let location): event.location = location
        }
        switch change.notes {
        case .keep: break
        case .clear: event.notes = nil
        case .set(let notes): event.notes = notes
        }
        if let name = change.calendar { event.calendar = try writable(.event, named: name) }
    }

    static func item(_ event: EKEvent) -> WebEvent {
        let identifier = event.eventIdentifier ?? event.calendarItemIdentifier
        return WebEvent(
            id: WebEventID.make(identifier: identifier, start: event.startDate), title: event.title ?? "",
            start: event.startDate, end: event.endDate, allDay: event.isAllDay, location: event.location, notes: event.notes,
            calendar: event.calendar?.title ?? "", color: event.calendar?.cgColor.flatMap(EventKitReader.hex),
            recurring: event.hasRecurrenceRules)
    }
}
