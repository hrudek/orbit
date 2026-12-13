import Contacts
import EventKit
import Foundation
import UserNotifications

/// Calendar and reminder actions. Changing and deleting only ever touches items the same mini-app
/// created (found through the journal); completing works on any reminder by title, as the owner asked.
/// EKEventStore is thread-safe.
final class EventKitWriter: @unchecked Sendable {
    private let store = EKEventStore()

    func perform(_ spec: ActionSpec, _ params: [String: ActionValue], app: MiniAppManifest, journal: ActionJournal) async throws -> String {
        func number(_ name: String) -> Double? { params[name]?.number }
        func text(_ name: String) -> String? { params[name]?.text }
        switch spec.category {
        case .calendar: try await ensureAccess(.event)
        default: try await ensureAccess(.reminder)
        }
        let now = Date.now
        switch spec.id {
        case "calendar.createEvent":
            guard let calendar = store.defaultCalendarForNewEvents else { throw ActionFailure("There is no calendar to add events to.") }
            let event = EKEvent(eventStore: store)
            event.calendar = calendar
            event.title = text("title")
            event.notes = text("notes")
            let start = now.addingTimeInterval((number("startsInMinutes") ?? 0) * 60)
            if params["allDay"]?.bool == true {
                event.isAllDay = true
                event.startDate = Calendar.current.startOfDay(for: start)
                event.endDate = event.startDate
            } else {
                event.startDate = start
                event.endDate = start.addingTimeInterval((number("durationMinutes") ?? 60) * 60)
            }
            try store.save(event, span: .thisEvent, commit: true)
            journal.append(ActionJournalEntry(appID: app.id, action: spec.id, kind: .event, identifiers: [event.eventIdentifier ?? ""]))
            return "Event added"

        case "calendar.updateLastEvent":
            let (_, event) = try lastEvent(app: app, journal: journal)
            if let title = text("title") { event.title = title }
            let duration = number("durationMinutes").map { $0 * 60 } ?? event.endDate.timeIntervalSince(event.startDate)
            if let minutes = number("startsInMinutes") { event.startDate = now.addingTimeInterval(minutes * 60) }
            event.endDate = event.startDate.addingTimeInterval(duration)
            try store.save(event, span: .thisEvent, commit: true)
            return "Event changed"

        case "calendar.deleteLastEvent":
            let (entry, event) = try lastEvent(app: app, journal: journal)
            try store.remove(event, span: .thisEvent, commit: true)
            journal.remove(entry.id)
            return "Event deleted"

        case "reminders.create":
            let reminder = EKReminder(eventStore: store)
            reminder.title = text("title")
            reminder.notes = text("notes")
            reminder.calendar = try list(named: text("list"))
            if let minutes = number("dueInMinutes") {
                reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute],
                                                                             from: now.addingTimeInterval(minutes * 60))
            }
            try store.save(reminder, commit: true)
            journal.append(ActionJournalEntry(appID: app.id, action: spec.id, kind: .reminder, identifiers: [reminder.calendarItemIdentifier]))
            return "Reminder added"

        case "reminders.setCompleted":
            let completed = params["completed"]?.bool ?? true
            let title = text("title") ?? ""
            let calendars = try text("list").map { [try list(named: $0, fallback: false)] }
            let predicate = completed
                ? store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
                : store.predicateForCompletedReminders(withCompletionDateStarting: nil, ending: nil, calendars: calendars)
            let changed = try await change(predicate, limit: 1) { reminder in
                guard reminder.title?.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame else { return false }
                reminder.isCompleted = completed
                return true
            }
            guard changed > 0 else { throw ActionFailure("No \(completed ? "open" : "completed") reminder with that title.") }
            return completed ? "Reminder completed" : "Reminder reopened"

        case "reminders.completeAll":
            let calendar = try list(named: text("list"), fallback: false)
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [calendar])
            let changed = try await change(predicate, limit: 500) { reminder in
                reminder.isCompleted = true
                return true
            }
            return "\(changed) reminders completed"

        case "reminders.deleteLast":
            guard let entry = journal.last(app: app.id, kind: .reminder) else { throw ActionFailure("This mini-app has not added a reminder.") }
            guard let reminder = entry.identifiers.first.flatMap({ store.calendarItem(withIdentifier: $0) }) as? EKReminder else {
                journal.remove(entry.id)
                throw ActionFailure("That reminder no longer exists.")
            }
            try store.remove(reminder, commit: true)
            journal.remove(entry.id)
            return "Reminder deleted"

        default:
            throw ActionFailure("\(spec.id) is not supported in this version of Orbit.")
        }
    }

    private func ensureAccess(_ type: EKEntityType) async throws {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess:
            return
        case .notDetermined, .writeOnly:
            let granted = type == .event ? try await store.requestFullAccessToEvents() : try await store.requestFullAccessToReminders()
            if granted { return }
        default:
            break
        }
        let name = type == .event ? "Calendars" : "Reminders"
        throw ActionFailure("Orbit has no full access to \(name). Allow it in Settings › Apps › Orbit › \(name).")
    }

    private func lastEvent(app: MiniAppManifest, journal: ActionJournal) throws -> (ActionJournalEntry, EKEvent) {
        guard let entry = journal.last(app: app.id, kind: .event) else { throw ActionFailure("This mini-app has not added an event.") }
        guard let event = entry.identifiers.first.flatMap({ store.event(withIdentifier: $0) }) else {
            journal.remove(entry.id)
            throw ActionFailure("That event no longer exists.")
        }
        return (entry, event)
    }

    /// The reminder list with that title; the default list when no name is given (or, with `fallback`, none matches).
    private func list(named name: String?, fallback: Bool = true) throws -> EKCalendar {
        let lists = store.calendars(for: .reminder)
        if let name, let match = lists.first(where: { $0.title.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return match
        }
        if name != nil, !fallback { throw ActionFailure("There is no reminder list with that name.") }
        guard let list = store.defaultCalendarForNewReminders() else { throw ActionFailure("There is no reminder list.") }
        return list
    }

    /// Fetches reminders, lets `body` change up to `limit` of them and saves; returns how many changed.
    private func change(_ predicate: NSPredicate, limit: Int, _ body: @escaping @Sendable (EKReminder) -> Bool) async throws -> Int {
        let result: Result<Int, ActionFailure> = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { [self] reminders in
                var changed = 0
                for reminder in reminders ?? [] where changed < limit {
                    if body(reminder) {
                        do {
                            try store.save(reminder, commit: false)
                            changed += 1
                        } catch {
                            continuation.resume(returning: .failure(ActionFailure("Saving the reminder failed.")))
                            return
                        }
                    }
                }
                do {
                    try store.commit()
                    continuation.resume(returning: .success(changed))
                } catch {
                    continuation.resume(returning: .failure(ActionFailure("Saving the reminders failed.")))
                }
            }
        }
        return try result.get()
    }
}

/// `contacts.create`.
final class ContactsWriter: @unchecked Sendable {
    private let store = CNContactStore()

    func create(_ params: [String: ActionValue]) async throws -> String {
        var status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .notDetermined {
            _ = try? await store.requestAccess(for: .contacts)
            status = CNContactStore.authorizationStatus(for: .contacts)
        }
        guard status == .authorized || status == .limited else {
            throw ActionFailure("Orbit has no access to Contacts. Allow it in Settings › Apps › Orbit › Contacts.")
        }
        let contact = CNMutableContact()
        contact.givenName = params["givenName"]?.text ?? ""
        contact.familyName = params["familyName"]?.text ?? ""
        if let phone = params["phone"]?.text {
            contact.phoneNumbers = [CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: phone))]
        }
        if let email = params["email"]?.text {
            contact.emailAddresses = [CNLabeledValue(label: CNLabelHome, value: email as NSString)]
        }
        let request = CNSaveRequest()
        request.add(contact, toContainerWithIdentifier: nil)
        try store.execute(request)
        return "Contact added"
    }
}

/// `notifications.*`: local notifications named per mini-app, so one mini-app never cancels another's.
final class NotificationWriter: Sendable {
    static func identifier(app: String, name: String) -> String {
        "orbit.miniapp.\(app).\(name)"
    }

    func perform(_ spec: ActionSpec, _ params: [String: ActionValue], app: MiniAppManifest) async throws -> String {
        let center = UNUserNotificationCenter.current()
        let name = params["name"]?.text ?? ""
        let identifier = Self.identifier(app: app.id, name: name)
        if spec.id == "notifications.cancel" {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return "Notification canceled"
        }
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            throw ActionFailure("Notifications are off for Orbit. Turn them on in Settings › Apps › Orbit › Notifications.")
        }
        let content = UNMutableNotificationContent()
        content.title = params["title"]?.text ?? app.name
        content.body = params["body"]?.text ?? ""
        content.sound = .default
        content.threadIdentifier = "orbit.miniapp.\(app.id)"
        content.userInfo = ["url": OrbitShared.miniAppURL(id: app.id).absoluteString]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, (params["inMinutes"]?.number ?? 1) * 60), repeats: false)
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        return "Notification scheduled"
    }
}
