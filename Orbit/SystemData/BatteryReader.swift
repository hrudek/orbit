import UIKit

enum BatteryReader {
    @MainActor
    static func current() -> BatteryStatus {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let state: BatteryStatus.State = switch device.batteryState {
        case .charging: .charging
        case .full: .full
        case .unplugged: .unplugged
        default: .unknown
        }
        return BatteryStatus(level: Double(device.batteryLevel), state: state)
    }
}
