import Foundation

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

/// The first launch offers "Allow All" once; it stays in the settings afterwards.
enum DataAccessOnboarding {
    static let key = "OrbitDataAccessOffered"

    static var isDue: Bool {
        !UserDefaults.standard.bool(forKey: key)
    }

    static func markOffered() {
        UserDefaults.standard.set(true, forKey: key)
    }
}
