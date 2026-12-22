import Foundation

struct DataReading: Equatable, Sendable {
    enum Status: String, Sendable {
        case ok
        case noData = "no_data"
        case noAccess = "no_access"
        case unknownKey = "unknown_key"
    }

    var key: String
    var label: String
    var status: Status
    var value: String?
    var number: Double?
    var permission: Permission?

    var json: JSONValue {
        var object: [String: JSONValue] = ["key": .string(key), "label": .string(label), "status": .string(status.rawValue)]
        if let value { object["value"] = .string(value) }
        if let number, status == .ok { object["number"] = .double(number) }
        switch status {
        case .ok: break
        case .noData: object["note"] = "Orbit has no value for this right now."
        case .noAccess: object["note"] = .string("Orbit is not allowed to read \(permission?.title ?? "this source"). The user can allow it under Data Access; the app shows a button for it.")
        case .unknownKey: object["note"] = "Not an Orbit data key. Use list_data_keys to find one."
        }
        return .object(object)
    }
}

enum ChatData {
    static let maxKeysPerRead = 24

    static func permission(for key: String) -> Permission? {
        switch DataCatalog.binding(for: key)?.source {
        case .steps, .health: .health
        case .system(let source):
            switch source {
            case .calendar, .upcoming, .shifts: .calendar
            case .reminders: .reminders
            case .contacts: .contacts
            case .location, .weather: .location
            case .motion: .motion
            case .battery, .queries, .appCalendars: nil
            }
        case .clock, nil: nil
        }
    }

    static func read(_ keys: [String], context: DataContext, access: [Permission: DataAccess]) -> [DataReading] {
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }.prefix(maxKeysPerRead).map { key in
            guard let binding = DataCatalog.binding(for: key) else {
                return DataReading(key: key, label: key, status: .unknownKey)
            }
            let permission = permission(for: key)
            let label = label(for: key)
            guard let value = context.value(for: key) else {
                let denied = permission.flatMap { access[$0] }.map { !$0.allowsReading } ?? false
                return DataReading(key: key, label: label, status: denied ? .noAccess : .noData, permission: permission)
            }
            let text: String = switch (binding.kind, value) {
            case (.number, .number): context.format(key: key, as: .unit)
            default: context.format(value, as: nil)
            }
            return DataReading(key: key, label: label, status: .ok, value: text, number: value.number, permission: permission)
        }
    }

    static func toolResult(_ readings: [DataReading], context: DataContext) -> String {
        let json: JSONValue = [
            "now": .string(context.format(.date(context.date), as: nil)),
            "results": .array(readings.map(\.json)),
        ]
        return (try? json.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    private static let fixedLabels = [
        "health.steps.today": "Steps today", "health.steps.goal": "Step goal", "health.steps.progress": "Step goal progress",
        "health.steps.updated": "Steps updated", "date.now": "Current time",
    ]

    private static let aggregationLabels: [HealthAggregation: String] = [
        .today: "today", .yesterday: "yesterday", .sum7d: "7-day total", .avg7d: "7-day average", .latest: "latest",
        .latestDate: "latest date", .latestValue: "latest value", .todayAvg: "today’s average", .todayMin: "today’s minimum",
        .todayMax: "today’s maximum", .min7d: "7-day minimum", .max7d: "7-day maximum", .countToday: "count today",
        .count7d: "7-day count", .durationToday: "duration today", .duration7d: "7-day duration",
    ]

    static func label(for key: String) -> String {
        if let label = fixedLabels[key] { return label }
        let parts = key.split(separator: ".").map(String.init)
        if parts.count == 3, parts[0] == "health", DataCatalog.healthType(id: parts[1]) != nil,
           let aggregation = HealthAggregation(rawValue: parts[2]), let suffix = aggregationLabels[aggregation] {
            let type = sentence(words(parts[1]))
            return aggregation == .today || aggregation == .yesterday ? "\(type) \(suffix)" : "\(type) (\(suffix))"
        }
        let rest = parts.first == "health" || parts.first == "device" ? parts.dropFirst() : parts[...]
        return sentence(rest.flatMap(words))
    }

    private static func words(_ id: String) -> [String] {
        var spaced = ""
        for character in id {
            if let last = spaced.last,
               (character.isUppercase && last.isLowercase) || (character.isNumber != last.isNumber && last != " ") {
                spaced.append(" ")
            }
            spaced.append(character)
        }
        return spaced.lowercased().split(separator: " ").map(String.init)
    }

    private static func sentence(_ words: [String]) -> String {
        let text = words.joined(separator: " ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static let systemTopics: [(terms: [String], germanTerms: [String], keys: [String])] = [
        (["calendar", "meeting", "meetings", "event", "events", "appointment", "appointments", "free", "busy", "schedule", "agenda"],
         ["kalender", "termin", "termine", "frei", "besprechung"],
         ["calendar.today.count", "calendar.today.remaining", "calendar.tomorrow.count", "calendar.next.title",
          "calendar.next.start", "calendar.next.end", "calendar.next.location", "calendar.next2.title", "calendar.next2.start",
          "calendar.next3.title", "calendar.next3.start", "calendar.freeUntil", "calendar.busyUntil"]),
        (["shift", "shifts"],
         ["schicht", "schichten", "dienst", "fruhschicht", "spatschicht", "nachtschicht"],
         ["shift.next.kind", "shift.next.start", "shift.next.end", "shift.next.days", "shift.next2.kind",
          "shift.next2.start", "shift.next3.kind", "shift.next3.start", "shift.count7d"]),
        (["reminder", "reminders", "todo", "todos", "tasks", "task", "overdue"],
         ["erinnerung", "erinnerungen", "aufgabe", "aufgaben", "uberfallig"],
         ["reminders.open.count", "reminders.today.count", "reminders.overdue.count", "reminders.next.title",
          "reminders.next.due", "reminders.next2.title", "reminders.next2.due", "reminders.next3.title"]),
        (["birthday", "birthdays"],
         ["geburtstag", "geburtstage"],
         ["contacts.birthdays.count", "contacts.birthdays.next.name", "contacts.birthdays.next.date",
          "contacts.birthdays.next.days", "contacts.birthdays.next.age", "contacts.birthdays.next2.name",
          "contacts.birthdays.next2.date"]),
        (["weather", "rain", "raining", "snow", "warm", "cold", "sunny", "umbrella", "sunrise", "sunset", "forecast", "degrees", "outside"],
         ["wetter", "regen", "regnet", "regnen", "schnee", "kalt", "sonnig", "schirm", "regenschirm", "sonnenaufgang", "sonnenuntergang", "vorhersage", "grad", "draussen"],
         ["weather.temperature", "weather.condition", "weather.high", "weather.low", "weather.precipitation",
          "weather.sunrise", "weather.sunset", "location.place"]),
        (["where", "location", "place", "city"],
         ["wo", "ort", "standort", "stadt"],
         ["location.place", "location.name", "location.updated"]),
        (["battery", "charging"],
         ["akku", "batterie", "ladt", "laden"],
         ["device.battery.level", "device.battery.state", "device.battery.charging"]),
        (["driving", "moving", "activity", "motion"],
         ["fahre"],
         ["motion.activity", "motion.updated"]),
    ]

    static let compactPrompt = CompactPrompt(bindings: CompactBinding.catalog, fallbackKeys: CompactBinding.fallbackKeys)

    static func healthTypes(in question: String) -> [String] {
        compactPrompt.namedTypes(in: question).filter { type in
            compactPrompt.bindings.contains { $0.type == type && $0.key.hasPrefix("health.") }
        }
    }

    static func suggestedKeys(for question: String, healthTypes extra: [String] = []) -> [String] {
        var types = healthTypes(in: question)
        for type in extra where !types.contains(type) { types.append(type) }
        var keys = types.isEmpty ? [] : compactPrompt.plan(for: question, types: types).bindings.map(\.key)
            .filter { $0 != DataKey.dateNow }
        let words = Set(PromptWords(question).all)
        for topic in systemTopics where !words.isDisjoint(with: topic.terms + topic.germanTerms) {
            keys += topic.keys
        }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }.prefix(maxKeysPerRead).map { $0 }
    }

    static func search(_ query: String, limit: Int = 30) -> [(key: String, label: String)] {
        var keys = suggestedKeys(for: query)
        let words = PromptWords(query).all.filter { $0.count >= 3 }
        if keys.count < limit, !words.isEmpty {
            for binding in compactPrompt.bindings where !keys.contains(binding.key) {
                let key = binding.key.lowercased()
                if words.contains(where: { key.contains($0) }) { keys.append(binding.key) }
                if keys.count >= limit { break }
            }
        }
        return keys.prefix(limit).map { ($0, label(for: $0)) }
    }

    static func searchResult(_ query: String) -> String {
        let found = search(query)
        let json: JSONValue = found.isEmpty
            ? ["keys": [], "note": "Nothing found. Try an English Health type such as sleep, heartRate, bodyMass, or a source such as calendar, weather, reminders."]
            : ["keys": .array(found.map { ["key": .string($0.key), "label": .string($0.label)] })]
        return (try? json.encoded()).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    static var keyGuide: String {
        let fixed = DataCatalog.sourceKeys.map(\.key).joined(separator: ", ")
        func ids(_ match: (HealthType) -> Bool) -> String {
            DataCatalog.healthTypes.filter(match).map(\.id).joined(separator: ", ")
        }
        let suffixes = { (specs: [AggregationSpec]) in specs.map(\.aggregation.rawValue).joined(separator: ", ") }
        return """
        Fixed keys: \(fixed)

        Health types are read as health.<type>.<aggregation>:
        - Totals (\(suffixes(DataCatalog.cumulativeAggregations))): \(ids { if case .quantity(cumulative: true, _) = $0.sample { true } else { false } })
        - Measurements (\(suffixes(DataCatalog.discreteAggregations))): \(ids { if case .quantity(cumulative: false, _) = $0.sample { true } else { false } })
        - Events and symptoms (\(suffixes(DataCatalog.categoryAggregations)), latestValue where they have values): \(ids { if case .category = $0.sample { true } else { false } })
        """
    }
}
