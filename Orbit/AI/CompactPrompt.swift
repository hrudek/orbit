import Foundation

/// A data key as the on-device prompt describes it.
struct CompactBinding: Hashable, Sendable {
    var key: String
    var kind: DataKey.Kind
    var display: DataDisplay?
    /// The name of its source or Health type, e.g. "Schlaf".
    var title: String

    /// The source or Health type the key belongs to: `sleep` for `health.sleep.asleep`,
    /// `heartRate` for `health.heartRate.latest`.
    var type: String {
        let parts = key.split(separator: ".")
        return parts.count > 2 ? String(parts[1]) : key
    }
}

/// Something people ask a mini-app to show, with the words that name it in German and English.
struct DataTopic: Sendable {
    /// Lowercase, without diacritics. A term of 5+ letters also matches compounds it starts
    /// ("schlafdauer"); a term with a space matches as a phrase.
    var terms: [String]
    /// Types in `CompactBinding.type`, most likely first.
    var types: [String]
    /// Types this topic goes before when the request names both: "calories I ate" means eaten,
    /// not burned, calories.
    var outranks: [String] = []
}

/// The instructions for the on-device model: a short format summary and the keys of at most
/// `maxTypes` data types, kept under `maxCharacters` so request, draft and reply fit its context window.
struct CompactPrompt: Sendable {
    static let maxBindings = 8
    static let maxTypes = 3
    static let maxKeysPerType = 3
    static let maxCharacters = 3_000
    /// Instructions plus request (and a repair round's draft and problems), leaving room for the reply.
    static let maxPromptCharacters = 7_500

    /// Every key, in catalog order.
    var bindings: [CompactBinding]
    /// Offered when the request names no data.
    var fallbackKeys: [String]
    var topics: [DataTopic] = DataTopic.all

    struct Plan: Equatable {
        var instructions: String
        var bindings: [CompactBinding]
    }

    /// Every type, in catalog order, without `date.now`.
    var types: [String] {
        var seen = Set<String>()
        return bindings.map(\.type).filter { $0 != DataKey.dateNow && seen.insert($0).inserted }
    }

    /// The types `request` names: topics first, then types whose key part or title contains a word of
    /// the request (fewest other words first). Whole words only, no guessing at stems.
    /// Topics come in the order the request names them; a whole word goes before a compound it starts
    /// ("herzfrequenzvariabilitat" is the HRV, not the heart rate).
    func namedTypes(in request: String) -> [String] {
        let words = Self.words(in: request)
        let phrase = " " + words.joined(separator: " ") + " "
        var named: [String] = []
        let found = topics.enumerated().compactMap { index, topic -> (whole: Bool, position: Int, index: Int, topic: DataTopic)? in
            var best: (whole: Bool, position: Int)?
            for term in topic.terms {
                let hit: (whole: Bool, position: Int)?
                if term.contains(" ") {
                    hit = phrase.range(of: " \(term) ").map { range in
                        (true, phrase[..<range.lowerBound].split(separator: " ").count)
                    }
                } else if let position = words.firstIndex(of: term) {
                    hit = (true, position)
                } else if term.count >= 5, let position = words.firstIndex(where: { $0.hasPrefix(term) }) {
                    hit = (false, position)
                } else {
                    hit = nil
                }
                if let hit, best.map({ (hit.whole ? 1 : 0, -hit.position) > ($0.whole ? 1 : 0, -$0.position) }) ?? true {
                    best = hit
                }
            }
            return best.map { ($0.whole, $0.position, index, topic) }
        }
        let foundTypes = Set(found.flatMap(\.topic.types))
        let matches = found.map { match in
            (leads: !foundTypes.isDisjoint(with: match.topic.outranks), whole: match.whole, position: match.position, index: match.index, types: match.topic.types)
        }
        for match in matches.sorted(by: { a, b in
            (a.leads ? 1 : 0, a.whole ? 1 : 0, -a.position, -a.index) > (b.leads ? 1 : 0, b.whole ? 1 : 0, -b.position, -b.index)
        }) {
            named += match.types
        }
        let content = Set(words.filter { $0.count >= 4 && !Self.stopwords.contains($0) })
        let titles = Dictionary(bindings.map { ($0.type, $0.title) }) { first, _ in first }
        let exact = types.compactMap { type -> (matched: Int, extra: Int, type: String)? in
            let names = Set(Self.words(in: type)).subtracting(Self.genericWords).union(Self.words(in: titles[type] ?? ""))
            let matched = names.intersection(content).count
            return matched > 0 ? (matched, names.count - matched, type) : nil
        }
        named += exact.enumerated().sorted { a, b in
            (a.element.matched, -a.element.extra, -a.offset) > (b.element.matched, -b.element.extra, -b.offset)
        }.map(\.element.type)
        var seen = Set<String>()
        return named.filter { types.contains($0) && seen.insert($0).inserted }
    }

    /// The keys of `types` (at most `maxTypes`), each type giving its first key before any gives a
    /// second; the aggregations the request names ("today", "week") come first. Always with `date.now`.
    func plan(for request: String, types picked: [String]) -> Plan {
        let words = Set(Self.words(in: request).map { Self.fieldWords[$0] ?? $0 })
        var chosen: [CompactBinding] = []
        let groups = picked.prefix(Self.maxTypes).map { type in
            bindings.filter { $0.type == type }.enumerated().sorted { a, b in
                let x = Self.fieldMatches(a.element.key, words), y = Self.fieldMatches(b.element.key, words)
                return x != y ? x > y : a.offset < b.offset
            }.map(\.element)
        }
        for round in 0..<Self.maxKeysPerType {
            for keys in groups where round < keys.count && chosen.count < Self.maxBindings - 1 {
                chosen.append(keys[round])
            }
        }
        if chosen.isEmpty {
            chosen = fallbackKeys.compactMap { key in bindings.first { $0.key == key } }
        }
        if let now = bindings.first(where: { $0.key == DataKey.dateNow }) {
            chosen.append(now)
        }
        var lines: [String] = []
        var included: [CompactBinding] = []
        var length = Self.header.count
        for binding in chosen {
            let type = [binding.kind.rawValue, binding.display?.rawValue].compactMap { $0 }.joined(separator: ", ")
            let line = "- \(binding.key) (\(type)): \(binding.title)"
            guard length + line.count + 1 <= Self.maxCharacters else { continue }
            length += line.count + 1
            lines.append(line)
            included.append(binding)
        }
        return Plan(instructions: Self.header + lines.joined(separator: "\n"), bindings: included)
    }

    static func fieldMatches(_ key: String, _ words: Set<String>) -> Int {
        Set(Self.words(in: String(key.split(separator: ".").last ?? ""))).intersection(words).count
    }

    /// Lowercased words without diacritics; camel case splits, so `distanceWalkingRunning` gives three.
    static func words(in text: String) -> [String] {
        var spaced = ""
        for character in text {
            if character.isUppercase, spaced.last?.isLowercase == true { spaced.append(" ") }
            spaced.append(character)
        }
        return spaced.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// German words for aggregations, which are named in English.
    static let fieldWords = ["heute": "today", "gestern": "yesterday", "zuletzt": "latest", "letzte": "latest", "letzter": "latest"]

    /// Words in type ids that say nothing about the data.
    static let genericWords: Set<String> = ["dietary", "apple", "event", "number", "count", "rate", "total", "test", "result",
                                            "time", "sports", "percentage", "average", "index", "body"]

    /// Filler words of requests in German and English.
    static let stopwords: Set<String> = [
        "eine", "einen", "einem", "einer", "eines", "meine", "meinen", "meinem", "meiner", "meines", "zeig", "zeige", "bitte",
        "letzte", "letzten", "nacht", "heute", "gestern", "woche", "verlauf", "lange", "viele", "habe", "show", "please",
        "last", "night", "today", "week", "with", "from", "that", "this", "what", "much", "many", "long", "ring", "widget",
    ]

    static let typeInstructions = """
    Pick the Orbit data types an app request needs: at most \(maxTypes), the most important first, none if no \
    type fits. The ids name Health data in English (heartRate is the heart rate, bodyMass the weight).
    """

    static let header = """
    You design a small app that runs inside Orbit, an iOS app. Fill in every field:
    - name: a short German name. symbol: an SF Symbol name such as figure.walk or moon.stars. \
    tint: the accent color. summary: one short German line.
    - blocks: up to \(OnDeviceDraftSchema.maxBlocks) parts, shown top to bottom. kind title: a heading (text). \
    kind text: a German sentence (text). kind value: a label (text) and the current value of key. \
    kind ring or progress: a label (text) and key as progress toward its goal.
    - key: one of the data keys below, or none for title and text.
    Write all text in German. Never write numbers or dates into text: pick a data key instead.

    Data keys:

    """
}

extension CompactBinding {
    /// Every key in `DataCatalog`: the fixed keys, then `health.<type>.<aggregation>` for each type.
    static var catalog: [CompactBinding] {
        let fixed = DataCatalog.sourceKeys.map { binding in
            CompactBinding(key: binding.key, kind: binding.kind, display: binding.display,
                           title: DataCatalog.sourceTitles[binding.source.name]?.title ?? "")
        }
        let typed = DataCatalog.healthTypes.flatMap { type in
            type.aggregations.map { spec in
                CompactBinding(key: "health.\(type.id).\(spec.aggregation.rawValue)", kind: spec.kind,
                               display: spec.kind == .number ? spec.display ?? type.display : nil, title: type.title)
            }
        }
        return fixed + typed
    }

    static let fallbackKeys = [DataKey.stepsToday, DataKey.stepsGoal, DataKey.stepsProgress]
}

extension DataTopic {
    static let all: [DataTopic] = [
        DataTopic(terms: ["sleep", "slept", "sleeping", "asleep", "schlaf", "schlafen", "geschlafen", "schlaft", "bedtime"],
                  types: ["sleep"]),
        DataTopic(terms: ["steps", "step", "schritte", "schritt", "schritten"], types: ["steps"]),
        DataTopic(terms: ["distance", "strecke", "kilometer", "gelaufen", "gegangen", "walked", "running", "laufen"],
                  types: ["distanceWalkingRunning"]),
        DataTopic(terms: ["calories", "calorie", "kalorien", "kcal", "energy", "energie", "verbrannt", "burned", "burnt"],
                  types: ["activeEnergyBurned", "basalEnergyBurned"]),
        DataTopic(terms: ["gegessen", "esse", "isst", "eat", "eaten", "ate", "eating", "ernahrung", "nutrition", "food"],
                  types: ["dietaryEnergyConsumed", "dietaryProtein"], outranks: ["activeEnergyBurned", "basalEnergyBurned"]),
        DataTopic(terms: ["heart", "heart rate", "herz", "herzfrequenz", "puls", "pulse", "herzschlag"], types: ["heartRate", "restingHeartRate"]),
        DataTopic(terms: ["ruhepuls", "resting"], types: ["restingHeartRate"]),
        DataTopic(terms: ["hrv", "variability", "variabilitat", "herzfrequenzvariabilitat"], types: ["heartRateVariabilitySDNN"]),
        DataTopic(terms: ["weight", "weigh", "gewicht", "wiege", "gewogen", "kilos", "abnehmen"], types: ["bodyMass"]),
        DataTopic(terms: ["bmi", "body mass index", "korpermasseindex"], types: ["bodyMassIndex"]),
        DataTopic(terms: ["korperfett", "body fat"], types: ["bodyFatPercentage"]),
        DataTopic(terms: ["water", "wasser", "getrunken", "trinken", "hydration"], types: ["dietaryWater"]),
        DataTopic(terms: ["koffein", "caffeine", "kaffee", "coffee"], types: ["dietaryCaffeine"]),
        DataTopic(terms: ["workout", "workouts", "training", "trainings", "trainiert", "sport", "exercise"], types: ["workout"]),
        DataTopic(terms: ["aktivitat", "activity", "ringe", "rings", "bewegen", "bewegung", "stehen"], types: ["activity"]),
        DataTopic(terms: ["blutdruck", "blood pressure"], types: ["bloodPressureSystolic", "bloodPressureDiastolic"]),
        DataTopic(terms: ["blutzucker", "glucose", "blood sugar"], types: ["bloodGlucose"]),
        DataTopic(terms: ["sauerstoff", "oxygen", "spo2"], types: ["oxygenSaturation"]),
        DataTopic(terms: ["atmung", "atemfrequenz", "respiratory", "breathing"], types: ["respiratoryRate"]),
        DataTopic(terms: ["temperatur", "temperature", "fieber", "fever"], types: ["bodyTemperature", "appleSleepingWristTemperature"]),
        DataTopic(terms: ["achtsamkeit", "mindful", "mindfulness", "meditation", "meditiert", "meditieren", "meditate"],
                  types: ["mindfulSession"]),
        DataTopic(terms: ["stimmung", "mood", "gefuhl", "gefuhle", "feeling", "feelings", "emotion"], types: ["stateOfMind"]),
        DataTopic(terms: ["stockwerke", "etagen", "treppen", "stairs", "floors"], types: ["flightsClimbed"]),
        DataTopic(terms: ["tageslicht", "daylight", "sonnenlicht", "sunlight"], types: ["timeInDaylight"]),
        DataTopic(terms: ["radfahren", "fahrrad", "cycling", "bike"], types: ["distanceCycling"]),
        DataTopic(terms: ["schwimmen", "geschwommen", "swimming", "swim", "swam"], types: ["distanceSwimming"]),
        DataTopic(terms: ["medikament", "medikamente", "tabletten", "medication", "medications", "pills"], types: ["medications"]),
        DataTopic(terms: ["ekg", "ecg"], types: ["ecg"]),
        DataTopic(terms: ["menstruation", "menstrual", "periode", "zyklus"], types: ["menstrualFlow"]),
        DataTopic(terms: ["larm", "noise", "lautstarke", "kopfhorer", "headphones"], types: ["environmentalAudioExposure", "headphoneAudioExposure"]),
    ]
}
