import Foundation

public enum OrbitShared {
    public static let appGroup = "group.dev.rudek.orbit"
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

    static func stableUUID(_ name: String) -> UUID {
        func fnv(_ seed: UInt64) -> UInt64 {
            var hash = seed
            for byte in name.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
            return hash
        }
        var bytes = withUnsafeBytes(of: fnv(0xcbf29ce484222325).bigEndian, Array.init)
            + withUnsafeBytes(of: fnv(0x84222325cbf29ce4).bigEndian, Array.init)
        bytes[6] = bytes[6] & 0x0f | 0x80
        bytes[8] = bytes[8] & 0x3f | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
