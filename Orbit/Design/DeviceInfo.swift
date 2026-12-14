import Foundation

/// The iPhone Orbit runs on, for the sidebar footer and Settings › This iPhone: the marketing name from the hardware
/// identifier (`utsname.machine`; in the simulator the simulated model), or the identifier itself where the table
/// doesn't know it. `UIDevice.name` needs an entitlement and says only "iPhone".
struct DeviceInfo {
    let identifier: String
    /// The marketing name: "iPhone Duo" when the system bar says so, else the simulator's or the table's name.
    let name: String?
    let isDuo: Bool

    static var current: DeviceInfo {
        let environment = ProcessInfo.processInfo.environment
        let identifier = hardwareIdentifier
        let isDuo = SystemBar.isDuo
        return DeviceInfo(identifier: identifier,
                          name: isDuo ? "iPhone Duo" : environment["SIMULATOR_DEVICE_NAME"] ?? models[identifier],
                          isDuo: isDuo)
    }

    var title: String { name ?? identifier }

    /// The layout Orbit uses, and the raw identifier when the table doesn't know it (so a Duo's can be reported).
    func subtitle(systemColumn: Bool) -> String {
        let layout = Self.layout(systemColumn: systemColumn)
        return Self.models[identifier] == nil && name != nil ? "\(layout) · \(identifier)" : layout
    }

    static func layout(systemColumn: Bool) -> String {
        systemColumn ? "Duo layout · system bar" : "Standard layout · header"
    }

    /// The hardware identifier; in the simulator the simulated model's.
    static var hardwareIdentifier: String {
        ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine()
    }

    /// Hardware identifiers of the iPhone Duo.
    static let duoIdentifiers: Set<String> = ["iPhone19,4"]

    private static func machine() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private static let models: [String: String] = [
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini",
        "iPhone14,5": "iPhone 13", "iPhone14,6": "iPhone SE", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
        "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17",
    ]
}
