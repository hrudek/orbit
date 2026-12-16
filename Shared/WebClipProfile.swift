import Foundation

enum WebClipProfile {
    static func data(id: String, label: String, icon: Data) throws -> Data {
        guard MiniAppValidator.isValidID(id) else { throw MiniAppFormatError.invalidID(id) }
        let identifier = "dev.rudek.orbit.homescreen.\(id)"
        let clip: [String: Any] = [
            "PayloadType": "com.apple.webClip.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": "\(identifier).clip",
            "PayloadUUID": OrbitShared.stableUUID("\(identifier).clip").uuidString,
            "PayloadDisplayName": label,
            "URL": "\(OrbitShared.urlScheme)://app/\(id)",
            "Label": label,
            "Icon": icon,
            "IsRemovable": true,
            "Precomposed": true,
            "FullScreen": true,
        ]
        let profile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": identifier,
            "PayloadUUID": OrbitShared.stableUUID(identifier).uuidString,
            "PayloadDisplayName": "Orbit · \(label)",
            "PayloadContent": [clip],
        ]
        return try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
    }
}
