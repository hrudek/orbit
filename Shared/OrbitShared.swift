import Foundation

public enum OrbitShared {
    public static let appGroup = "group.dev.rudek.orbit"
    public static let cloudContainer = "iCloud.dev.rudek.orbit"

    public static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroup)
    }
}
