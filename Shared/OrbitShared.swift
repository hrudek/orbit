import Foundation

public enum OrbitShared {
    public static let appGroup = "group.dev.rudek.orbit"
    public static let cloudContainer = "iCloud.dev.rudek.orbit"
    public static let urlScheme = "orbit"

    public static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroup)
    }

    // Unsigned simulator builds have no App Group; they fall back to Application Support.
    public static var containerURL: URL {
        #if canImport(Darwin)
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return url
        }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Orbit", directoryHint: .isDirectory)
    }

    public static func miniAppURL(id: String) -> URL {
        URL(string: "\(urlScheme)://miniapp/\(id)")!
    }

    public static func miniAppID(in url: URL) -> String? {
        guard url.scheme == urlScheme, url.host() == "miniapp" else { return nil }
        return url.pathComponents.dropFirst().first
    }
}
