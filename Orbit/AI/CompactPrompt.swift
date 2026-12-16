import Foundation

struct CompactBinding: Hashable, Sendable {
    var key: String
    var kind: DataKey.Kind
    var display: DataDisplay?
    var title: String
    var germanAlias: String?

    var type: String {
        let parts = key.split(separator: ".")
        return parts.count > 2 ? String(parts[1]) : key
    }
}

struct DataTopic: Sendable {
    var terms: [String]
    var germanTerms: [String] = []
    var types: [String]
    var outranks: [String] = []

    var allTerms: [String] { terms + germanTerms }
}

struct CompactPrompt: Sendable {
    static let maxBindings = 8
    static let maxTypes = 3
    static let maxKeysPerType = 3
    static let maxCharacters = 3_000
    static let maxPromptCharacters = 7_500

    var bindings: [CompactBinding]
    var fallbackKeys: [String]
    var topics: [DataTopic] = DataTopic.all

    struct Plan: Equatable {
        var instructions: String
        var bindings: [CompactBinding]
    }

    var types: [String] {
        var seen = Set<String>()
        return bindings.map(\.type).filter { $0 != DataKey.dateNow && seen.insert($0).inserted }
    }

    func namedTypes(in request: String) -> [String] {
        let words = Self.words(in: request)
        let phrase = " " + words.joined(separator: " ") + " "
        var named: [String] = []
        let found = topics.enumerated().compactMap { index, topic -> (whole: Bool, position: Int, index: Int, topic: DataTopic)? in
            var best: (whole: Bool, position: Int)?
            for term in topic.allTerms {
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
        let aliases = Dictionary(bindings.map { ($0.type, $0.germanAlias ?? $0.title) }) { first, _ in first }
        let titles = Dictionary(bindings.map { ($0.type, $0.title) }) { first, _ in first }
        let exact = types.compactMap { type -> (matched: Int, extra: Int, type: String)? in
            let names = Set(Self.words(in: type)).subtracting(Self.genericWords).union(Self.words(in: aliases[type] ?? ""))
            let matched = names.intersection(content).count
            return matched > 0 ? (matched, names.count - matched, type) : nil
        }
        named += exact.enumerated().sorted { a, b in
            (a.element.matched, -a.element.extra, -a.offset) > (b.element.matched, -b.element.extra, -b.offset)
        }.map(\.element.type)
        named += types.filter { type in
            let required = Set(Self.words(in: titles[type] ?? "").filter { $0.count >= 4 })
                .subtracting(Self.genericWords).subtracting(Self.titleStopwords)
            return !required.isEmpty && required.isSubset(of: content)
        }
        var seen = Set<String>()
        return named.filter { types.contains($0) && seen.insert($0).inserted }
    }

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

    static let fieldWords = ["heute": "today", "gestern": "yesterday", "zuletzt": "latest", "letzte": "latest", "letzter": "latest"]

    static let titleStopwords: Set<String> = ["falls"]

    static let genericWords: Set<String> = ["dietary", "apple", "event", "number", "count", "rate", "total", "test", "result",
                                            "time", "sports", "percentage", "average", "index", "body"]

    static let stopwords: Set<String> = Set(["show", "please", "last", "night", "today", "week", "with", "from",

        "that", "this", "what", "much", "many", "long", "ring", "widget"]).union(germanStopwords)

    static let germanStopwords: Set<String> = ["eine", "einen", "einem", "einer", "eines", "meine", "meinen",

        "meinem", "meiner", "meines", "zeig", "zeige", "bitte", "letzte", "letzten", "nacht", "heute", "gestern",

        "woche", "verlauf", "lange", "viele", "habe"]

    static let typeInstructions = """
    Pick the Orbit data types an app request needs: at most \(maxTypes), the most important first, none if no \
    type fits. The ids name Health data in English (heartRate is the heart rate, bodyMass the weight).
    """

    static let header = """
    You design a small app that runs inside Orbit, an iOS app. Fill in every field:
    - name: a short name. symbol: an SF Symbol name such as figure.walk or moon.stars. \
    tint: the accent color. summary: one short line.
    - blocks: up to \(OnDeviceDraftSchema.maxBlocks) parts, shown top to bottom. kind title: a heading (text). \
    kind text: a sentence (text). kind value: a label (text) and the current value of key. \
    kind ring or progress: a label (text) and key as progress toward its goal.
    - key: one of the data keys below, or none for title and text.
    Write all text in the language of the request. Never write numbers or dates into text: pick a data key instead.

    Data keys:

    """
}

extension CompactBinding {
    static var catalog: [CompactBinding] {
        let fixed = DataCatalog.sourceKeys.map { binding in
            let source = DataCatalog.sourceTitles[binding.source.name]
            return CompactBinding(key: binding.key, kind: binding.kind, display: binding.display,
                                  title: source?.title ?? "", germanAlias: source?.germanAlias)
        }
        let typed = DataCatalog.healthTypes.flatMap { type in
            type.aggregations.map { spec in
                CompactBinding(key: "health.\(type.id).\(spec.aggregation.rawValue)", kind: spec.kind,
                               display: spec.kind == .number ? spec.display ?? type.display : nil, title: type.title,
                               germanAlias: type.germanAlias)
            }
        }
        return fixed + typed
    }

    static let fallbackKeys = [DataKey.stepsToday, DataKey.stepsGoal, DataKey.stepsProgress]
}

extension DataTopic {
    static let all: [DataTopic] = [
        DataTopic(terms: ["sleep", "slept", "sleeping", "asleep", "bedtime"], germanTerms: ["schlaf", "schlafen", "geschlafen", "schlaft"], types: ["sleep"]),
        DataTopic(terms: ["steps", "step"], germanTerms: ["schritte", "schritt", "schritten"], types: ["steps"]),
        DataTopic(terms: ["distance", "kilometer", "walked", "running"], germanTerms: ["strecke", "gelaufen", "gegangen", "laufen"], types: ["distanceWalkingRunning"]),
        DataTopic(terms: ["calories", "calorie", "kcal", "energy", "burned", "burnt"], germanTerms: ["kalorien", "energie", "verbrannt"], types: ["activeEnergyBurned", "basalEnergyBurned"]),
        DataTopic(terms: ["eat", "eaten", "ate", "eating", "nutrition", "food"], germanTerms: ["gegessen", "esse", "isst", "ernahrung"], types: ["dietaryEnergyConsumed", "dietaryProtein"], outranks: ["activeEnergyBurned", "basalEnergyBurned"]),
        DataTopic(terms: ["heart", "heart rate", "pulse"], germanTerms: ["herz", "herzfrequenz", "puls", "herzschlag"], types: ["heartRate", "restingHeartRate"]),
        DataTopic(terms: ["resting"], germanTerms: ["ruhepuls"], types: ["restingHeartRate"]),
        DataTopic(terms: ["hrv", "variability"], germanTerms: ["variabilitat", "herzfrequenzvariabilitat"], types: ["heartRateVariabilitySDNN"]),
        DataTopic(terms: ["weight", "weigh", "kilos"], germanTerms: ["gewicht", "wiege", "gewogen", "abnehmen"], types: ["bodyMass"]),
        DataTopic(terms: ["bmi", "body mass index"], germanTerms: ["korpermasseindex"], types: ["bodyMassIndex"]),
        DataTopic(terms: ["body fat"], germanTerms: ["korperfett"], types: ["bodyFatPercentage"]),
        DataTopic(terms: ["water", "hydration"], germanTerms: ["wasser", "getrunken", "trinken"], types: ["dietaryWater"]),
        DataTopic(terms: ["caffeine", "coffee"], germanTerms: ["koffein", "kaffee"], types: ["dietaryCaffeine"]),
        DataTopic(terms: ["workout", "workouts", "training", "trainings", "sport", "exercise"], germanTerms: ["trainiert"], types: ["workout"]),
        DataTopic(terms: ["activity", "rings"], germanTerms: ["aktivitat", "ringe", "bewegen", "bewegung", "stehen"], types: ["activity"]),
        DataTopic(terms: ["blood pressure"], germanTerms: ["blutdruck"], types: ["bloodPressureSystolic", "bloodPressureDiastolic"]),
        DataTopic(terms: ["glucose", "blood sugar"], germanTerms: ["blutzucker"], types: ["bloodGlucose"]),
        DataTopic(terms: ["oxygen", "spo2"], germanTerms: ["sauerstoff"], types: ["oxygenSaturation"]),
        DataTopic(terms: ["respiratory", "breathing"], germanTerms: ["atmung", "atemfrequenz"], types: ["respiratoryRate"]),
        DataTopic(terms: ["temperature", "fever"], germanTerms: ["temperatur", "fieber"], types: ["bodyTemperature", "appleSleepingWristTemperature"]),
        DataTopic(terms: ["mindful", "mindfulness", "meditation", "meditate"], germanTerms: ["achtsamkeit", "meditiert", "meditieren"], types: ["mindfulSession"]),
        DataTopic(terms: ["mood", "feeling", "feelings", "emotion"], germanTerms: ["stimmung", "gefuhl", "gefuhle"], types: ["stateOfMind"]),
        DataTopic(terms: ["stairs", "floors"], germanTerms: ["stockwerke", "etagen", "treppen"], types: ["flightsClimbed"]),
        DataTopic(terms: ["daylight", "sunlight"], germanTerms: ["tageslicht", "sonnenlicht"], types: ["timeInDaylight"]),
        DataTopic(terms: ["cycling", "bike"], germanTerms: ["radfahren", "fahrrad"], types: ["distanceCycling"]),
        DataTopic(terms: ["swimming", "swim", "swam"], germanTerms: ["schwimmen", "geschwommen"], types: ["distanceSwimming"]),
        DataTopic(terms: ["medication", "medications", "pills"], germanTerms: ["medikament", "medikamente", "tabletten"], types: ["medications"]),
        DataTopic(terms: ["ecg"], germanTerms: ["ekg"], types: ["ecg"]),
        DataTopic(terms: ["menstruation", "menstrual"], germanTerms: ["periode", "zyklus"], types: ["menstrualFlow"]),
        DataTopic(terms: ["noise", "headphones"], germanTerms: ["larm", "lautstarke", "kopfhorer"], types: ["environmentalAudioExposure", "headphoneAudioExposure"]),
    ]
}
