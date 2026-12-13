import Foundation

/// A source the "Alles erlauben" flow asks iOS for. iOS shows its own dialog for each; the app
/// cannot grant itself anything.
public enum Permission: String, CaseIterable, Identifiable, Sendable {
    case health, calendar, reminders, location, contacts, motion

    public var id: Self { self }

    public var title: String {
        switch self {
        case .health: "Health"
        case .calendar: "Kalender"
        case .reminders: "Erinnerungen"
        case .location: "Standort und Wetter"
        case .contacts: "Kontakte"
        case .motion: "Bewegung und Fitness"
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
        case .health: "Schritte und weitere Gesundheitsdaten für Mini-Apps und Widgets. Orbit liest nur."
        case .calendar: "Die nächsten Termine von heute und morgen, wie viele heute anstehen und bis wann du frei bist."
        case .reminders: "Offene, heute fällige und überfällige Erinnerungen."
        case .location: "Dein Ort und das Wetter dort. Für das Wetter geht der auf etwa einen Kilometer gerundete Standort an Open-Meteo."
        case .contacts: "Geburtstage deiner Kontakte in den nächsten 30 Tagen. Orbit liest nur Namen und Geburtstage."
        case .motion: "Ob du gerade gehst, läufst, Rad oder Auto fährst; dazu der Schrittzähler, solange Orbit offen ist."
        }
    }
}

public enum DataAccess: Hashable, Sendable {
    case notDetermined
    case granted
    /// Contacts: only the contacts the person picked.
    case limited
    /// Calendar: only adding events, no reading.
    case writeOnly
    /// Health: asked; HealthKit never tells whether reading was allowed.
    case requested
    case denied
    /// Blocked by Screen Time or a profile.
    case restricted
    case unavailable

    public var label: String {
        switch self {
        case .notDetermined: "Nicht gefragt"
        case .granted: "Erlaubt"
        case .limited: "Eingeschränkt"
        case .writeOnly: "Nur hinzufügen"
        case .requested: "Angefragt"
        case .denied: "Abgelehnt"
        case .restricted: "Gesperrt"
        case .unavailable: "Nicht verfügbar"
        }
    }

    /// iOS will show its dialog when the app asks; otherwise only the Settings app changes it.
    public var canRequest: Bool {
        self == .notDetermined || self == .writeOnly
    }

    /// Orbit can read at least some data.
    public var allowsReading: Bool {
        self == .granted || self == .limited || self == .requested
    }
}
