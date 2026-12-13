import Foundation

enum KeyboardStatus: Equatable {
    case enabled
    case disabled
    case unknown

    static let extensionID = "dev.rudek.orbit.keyboard"

    /// `activeKeyboards` is the system's `AppleKeyboards` list. iOS does not promise apps can read it,
    /// so a missing list means unknown, not disabled.
    init(activeKeyboards: [String]?) {
        guard let activeKeyboards else {
            self = .unknown
            return
        }
        self = activeKeyboards.contains(Self.extensionID) ? .enabled : .disabled
    }

    static func current() -> KeyboardStatus {
        KeyboardStatus(activeKeyboards: UserDefaults.standard.stringArray(forKey: "AppleKeyboards"))
    }
}

enum Greeting {
    static func text(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<11: "Guten Morgen"
        case 11..<18: "Guten Tag"
        case 18..<23: "Guten Abend"
        default: "Hallo"
        }
    }
}

/// The first launch offers "Alles erlauben" once; it stays in the settings afterwards.
enum DataAccessOnboarding {
    static let key = "OrbitDataAccessOffered"

    static var isDue: Bool {
        !UserDefaults.standard.bool(forKey: key)
    }

    static func markOffered() {
        UserDefaults.standard.set(true, forKey: key)
    }
}
