import Foundation

public enum Permission: String, CaseIterable, Identifiable, Sendable {
    case health, calendar, reminders, location, contacts, motion

    public var id: Self { self }

    public var title: String {
        switch self {
        case .health: "Health"
        case .calendar: "Calendar"
        case .reminders: "Reminders"
        case .location: "Location and Weather"
        case .contacts: "Contacts"
        case .motion: "Motion and Fitness"
        }
    }

    public var symbol: String {
        switch self {
        case .health: "heart.fill"
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .location: "location.fill"
        case .contacts: "person.crop.circle"
        case .motion: "figure.walk.motion"
        }
    }

    public var explanation: String {
        switch self {
        case .health: "Steps, sleep, heart rate, workouts and every other Health type. Orbit writes only what an app you allowed logs."
        case .calendar: "Your next events today and tomorrow, how many are left today and until when you are free."
        case .reminders: "Open, due and overdue reminders."
        case .location: "Your place and its weather. For the weather, your location rounded to about one kilometer is sent to Open-Meteo."
        case .contacts: "Your contacts' birthdays in the next 30 days. Orbit adds a contact only for an app you allowed to."
        case .motion: "Whether you are walking, running, cycling or driving, and the step counter while Orbit is open."
        }
    }
}

public enum DataAccess: Hashable, Sendable {
    case notDetermined
    case granted
    case limited
    case writeOnly
    case requested
    case denied
    case restricted
    case unavailable

    public var label: String {
        switch self {
        case .notDetermined: "Not asked"
        case .granted: "Allowed"
        case .limited: "Limited"
        case .writeOnly: "Add only"
        case .requested: "Asked"
        case .denied: "Denied"
        case .restricted: "Restricted"
        case .unavailable: "Not available"
        }
    }

    public var canRequest: Bool {
        self == .notDetermined || self == .writeOnly
    }

    public var allowsReading: Bool {
        self == .granted || self == .limited || self == .requested
    }
}
