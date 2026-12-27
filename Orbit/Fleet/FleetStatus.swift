import Foundation

/// What a machine's tile says: one state and one line, the most important first.
struct FleetStatus: Equatable, Sendable {
    enum Level: Equatable, Sendable {
        case online, warning, critical, offline, unknown
        /// The report is too old to say.
        case stale
    }

    var level: Level
    var line: String
}

extension FleetStatus {
    init(_ machine: FleetMachine, stale: Bool, now: Date) {
        let ago = machine.lastSeen.map { FleetFormat.ago($0, now: now) }
        let problem = Self.headline(machine.issues)
        level = stale ? .stale : machine.level
        if machine.online == false {
            line = ["Offline", ago].compactMap(\.self).joined(separator: " · ")
        } else if let problem {
            line = problem
        } else if stale {
            line = ago.map { "Seen \($0)" } ?? "State unknown"
        } else {
            line = Self.connections(machine) ?? machine.os ?? (machine.online == nil ? "State unknown" : "Online")
        }
    }

    /// "5 failed units · +1" for "5 failed units: a, b, c" and one more issue.
    private static func headline(_ issues: [FleetMachine.Issue]) -> String? {
        guard let text = issues.first?.text else { return nil }
        let start = text.range(of: ": ").map { String(text[..<$0.lowerBound]) } ?? text
        return issues.count > 1 ? "\(start) · +\((issues.count - 1).formatted())" : start
    }

    /// "Tailscale · T3 running"
    private static func connections(_ machine: FleetMachine) -> String? {
        var parts: [String] = []
        switch machine.tailscale?.state {
        case .on: parts.append("Tailscale")
        case .off: parts.append("Tailscale off")
        case .unknown where machine.online == true: parts.append("Online")
        case .unknown, nil: break
        }
        switch machine.t3?.state {
        case .running: parts.append("T3 running")
        case .installed: parts.append("T3 stopped")
        case .unknown: parts.append("T3 unknown")
        case .missing, nil: break
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension FleetMachine {
    /// What the report says, however old it is.
    var level: FleetStatus.Level {
        if online == false { return .offline }
        if let issue = issues.first { return issue.critical ? .critical : .warning }
        return online == nil ? .unknown : .online
    }

    /// The level that makes the machine need attention. A phone is usually asleep, so an offline one does not.
    var attention: FleetStatus.Level? {
        switch level {
        case .critical, .warning: level
        case .offline: kind == .phone ? nil : .offline
        case .online, .unknown, .stale: nil
        }
    }
}

extension FleetStatus.Level {
    var title: String {
        switch self {
        case .online: "Online"
        case .warning: "Needs attention"
        case .critical: "Problem"
        case .offline: "Offline"
        case .unknown: "Unknown"
        case .stale: "Not current"
        }
    }
}

enum FleetFormat {
    static func ago(_ date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return switch minutes {
        case ..<1: "just now"
        case ..<60: "\(minutes) min ago"
        case ..<(24 * 60): "\(minutes / 60) hr ago"
        case ..<(48 * 60): "1 day ago"
        default: "\((minutes / 60 / 24).formatted()) days ago"
        }
    }

    /// The time of a check, with its day unless that is today.
    static func time(_ date: Date, now: Date, locale: Locale = .current, calendar: Calendar = .current) -> String {
        let today = calendar.isDate(date, inSameDayAs: now)
        var style = Date.FormatStyle(date: today ? .omitted : .abbreviated, time: .shortened, locale: english(locale), calendar: calendar)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    static func percent(_ fraction: Double, locale: Locale = .current) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// "3 days, 1 hr"
    static func uptime(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let minutes = Int(min(seconds, 1e12) / 60)
        let (days, hours) = (minutes / 60 / 24, minutes / 60 % 24)
        if days > 0 {
            let start = days == 1 ? "1 day" : "\(days.formatted(.number.locale(locale))) days"
            return hours > 0 ? "\(start), \(hours) hr" : start
        }
        return hours > 0 ? "\(hours) hr, \(minutes % 60) min" : "\(minutes) min"
    }

    /// The UI is English; only the region decides how numbers look.
    private static func english(_ locale: Locale) -> Locale {
        var components = Locale.Components(locale: locale)
        components.languageComponents = Locale.Language.Components(languageCode: .english, region: locale.region)
        return Locale(components: components)
    }
}
