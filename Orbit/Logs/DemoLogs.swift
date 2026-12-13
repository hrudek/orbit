import Foundation

/// Made-up entries for `-OrbitDemoData`, covering every source and level.
enum DemoLogs {
    static func entries(now: Date) -> [OrbitLogEntry] {
        func at(_ minutesAgo: Double) -> Date { now.addingTimeInterval(-minutesAgo * 60) }
        return [
            OrbitLogEntry(date: at(1), level: .info, source: .app, category: "sync", message: "Synced 3 mini-apps from Executor"),
            OrbitLogEntry(date: at(2), level: .error, source: .app, category: "executor",
                          message: "t3_thread_launch failed: The request timed out."),
            OrbitLogEntry(date: at(4), level: .notice, source: .widgets, category: "timeline", message: "Built timeline for Steps (systemSmall)"),
            OrbitLogEntry(date: at(6), level: .debug, source: .osLog, subsystem: "com.apple.network", category: "connection",
                          message: "nw_connection_start [C4] started"),
            OrbitLogEntry(date: at(9), level: .info, source: .keyboard, category: "lifecycle", message: "Keyboard opened"),
            OrbitLogEntry(date: at(30), level: .error, source: .metricKit, category: "Hang", message: "Hang: 2.4 sec",
                          detail: "MetricKit hang\nhangDuration: 2.4 sec\n\nCall stack (attributed thread):\n0  Orbit  + 482112\n1  SwiftUI  + 91234"),
            OrbitLogEntry(date: at(95), level: .fault, source: .imported, subsystem: "dev.rudek.orbit", category: "Crash",
                          message: "Orbit – Crash: EXC_BREAKPOINT (SIGTRAP)",
                          detail: "Crash report\nApp: Orbit\nApp version: 0.1.0 (1)\nOS: iPhone OS 27.1 (24B5)\nException: EXC_BREAKPOINT (SIGTRAP)\n\nCrashed thread 0 (com.apple.main-thread):\n0  Orbit  MiniAppStore.load() + 120\n1  Orbit  OrbitModel.launched() + 64",
                          origin: "Orbit-2026-12-13-084102.ips"),
            OrbitLogEntry(date: at(180), level: .info, source: .app, category: "ai", message: "Generated mini-app water-glasses with Anthropic"),
        ]
    }
}
