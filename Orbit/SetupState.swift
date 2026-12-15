import Foundation

enum DataAccessOnboarding {
    static let key = "OrbitDataAccessOffered"

    static var isDue: Bool {
        !UserDefaults.standard.bool(forKey: key)
    }

    static func markOffered() {
        UserDefaults.standard.set(true, forKey: key)
    }
}
