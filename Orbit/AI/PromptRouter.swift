import Foundation

struct MiniAppRef: Hashable, Sendable, Identifiable {
    var id: String
    var name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(_ manifest: MiniAppManifest) {
        self.init(id: manifest.id, name: manifest.name)
    }
}

enum MiniAppTarget: Equatable, Sendable {
    case one(MiniAppRef)
    case several([MiniAppRef])
    case none(String)
}

enum MiniAppAction: String, Equatable, Sendable {
    case delete, open
}

enum PromptIntent: Equatable, Sendable {
    case answer
    case build
    case change(MiniAppRef)
    case manage(MiniAppAction, MiniAppTarget)
    case reply(ChatNotice)
    case shortcut(ShortcutCommand)
}

enum ChatNotice: Equatable, Sendable {
    case healthData
    case bulkDelete
    case nothing

    var text: String {
        switch self {
        case .healthData:
            "I can’t delete Health data from the chat – Orbit only reads it. You can manage and delete it in the Health app."
        case .bulkDelete:
            "I can only delete one app at a time. To remove several, use the Apps screen."
        case .nothing:
            "Okay, nothing deleted."
        }
    }
}

enum PromptRouter {
    static func intent(of prompt: String, apps: [MiniAppRef], shortcuts: [MiniAppRef] = []) -> PromptIntent {
        let words = PromptWords(prompt)
        guard !words.all.isEmpty else { return .answer }
        if let command = ShortcutRouter.command(in: prompt) { return .shortcut(command) }
        if let action = managementAction(in: words) {
            let rest = action.verbIndex < 0 ? Array(words.all.dropLast()) : Array(words.all.dropFirst(action.verbIndex + 1))
            if namesServiceItem(rest) && !namesApp(rest) { return .answer }
            if !namesExactly(rest, apps + shortcuts), namesIcon(rest, shortcuts: shortcuts) { return .answer }
            if action.action == .delete, let notice = deleteNotice(rest) { return .reply(notice) }
            if rest.contains(where: negations.contains) { return .answer }
            let query = words.remainder(afterVerbAt: action.verbIndex)
            guard !query.isEmpty else { return .answer }
            let minimum = action.action == .delete && !namesApp(rest) ? 2 : 1
            let target = MiniAppResolver.resolve(query.joined(separator: " "), in: apps, minimumScore: minimum)
            if case .none = target,
               case .one(let shortcut) = MiniAppResolver.resolve(query.joined(separator: " "), in: shortcuts, minimumScore: 2) {
                return .shortcut(ShortcutCommand(action: action.action == .delete ? .delete : .open, name: shortcut.name))
            }
            return .manage(action.action, target)
        }
        if isBuildRequest(words) { return .build }
        if let verb = words.firstIndex(in: changeVerbs, within: 4), !words.all.prefix(verb).contains(where: negations.contains),
           !namesServiceItem(Array(words.all.dropFirst(verb + 1))) {
            let query = words.remainder(afterVerbAt: verb)
            let minimum = namesApp(Array(words.all.dropFirst(verb + 1))) ? 1 : 2
            if case .one(let app) = MiniAppResolver.resolve(query.joined(separator: " "), in: apps, phrase: true,
                                                            minimumScore: minimum) {
                return .change(app)
            }
        }
        return .answer
    }

    static func namesIcon(_ words: [String], shortcuts: [MiniAppRef]) -> Bool {
        let icons: Set<String> = ["icon", "icons", "symbol"]
        let phrase = words.indices.contains { index in
            guard icons.contains(words[index]) else { return false }
            let before = index > 0 ? words[index - 1] : ""
            let after = index + 1 < words.count ? words[index + 1] : ""
            return ["app", "store"].contains(before) || ["fur", "von", "vom", "for", "of", "from"].contains(after)
        }
        guard !phrase else { return true }
        guard words.contains(where: icons.contains) else { return false }
        let others = words.filter { !icons.contains($0) && $0 != "s" && !["shortcut", "shortcuts", "verknupfung"].contains($0) }
        let windows = others.indices.flatMap { start in
            (start..<others.count).map { others[start...$0].joined() }
        }
        return shortcuts.contains { shortcut in
            let name = PromptWords(shortcut.name).all.joined()
            return !name.isEmpty && windows.contains { $0 == name || $0 == name + "s" }
        }
    }

    static func namesExactly(_ words: [String], _ refs: [MiniAppRef]) -> Bool {
        let articles = Set(["the", "a", "an", "my"]).union(germanArticles)
        let bare = words.filter { !articles.contains($0) }
        return refs.contains { PromptWords($0.name).all == bare }
    }

    static func namesApp(_ words: [String]) -> Bool {
        words.contains { word in
            ["app", "apps", "miniapp", "miniapps", "widget", "widgets", "anwendung"].contains(word)
                || (word.count > 6 && (word.hasSuffix("widget") || word.hasSuffix("miniapp")))
        }
    }

    static func namesServiceItem(_ words: [String]) -> Bool {
        words.contains { word in
            serviceItems.contains(word) || (word.count > 5 && serviceEndings.contains { word.hasSuffix($0) })
        }
    }

    static let serviceItems: Set<String> = Set([
        "mail", "mails", "email", "emails", "inbox", "message", "messages", "draft", "drafts", "thread", "threads",
        "newsletter", "attachment", "attachments", "event", "events", "meeting", "meetings", "invite", "invitation",
        "file", "files", "document", "documents", "folder", "issue", "issues", "ticket", "tickets", "pr", "repo",
        "repository", "comment", "comments", "note", "notes", "task", "tasks", "todo", "todos", "contact", "contacts",
        "gmail", "github", "slack", "linear", "notion", "drive",
    ]).union(germanServiceItems)
    static let germanServiceItems: Set<String> = [
        "posteingang", "nachricht", "nachrichten", "entwurf", "entwurfe", "anhang", "termin", "termine", "einladung",
        "datei", "dateien", "dokument", "dokumente", "ordner", "kommentar", "notiz", "notizen", "aufgabe", "aufgaben",
        "kontakt", "kontakte",
    ]

    static let serviceEndings = ["mail", "mails", "meeting"] + germanServiceEndings

    static let germanServiceEndings: [String] = ["nachricht", "nachrichten", "termin", "datei", "ordner"]

    static func deleteNotice(_ words: [String]) -> ChatNotice? {
        if words.contains(where: { ["nothing", "nichts"].contains($0) }) { return .nothing }
        if words.contains(where: { word in
            dataWords.contains(word) || germanDataEndings.contains { word.count > $0.count + 2 && word.hasSuffix($0) }
        }) { return .healthData }
        if words.contains(where: { ["all", "alle", "allen", "alles", "everything", "every"].contains($0) }) { return .bulkDelete }
        return nil
    }

    static let dataWords: Set<String> = Set(["data", "count", "history", "entries", "records", "samples"]).union(germanDataWords)

    static let germanDataWords: Set<String> = ["daten", "verlauf", "werte", "eintrage", "messwerte"]

    static let germanDataEndings: [String] = ["daten", "werte", "verlauf", "eintrage", "eintraege", "termine",

        "aufzeichnungen", "aufzeichnung", "phasen", "dauer", "zahl", "historie", "protokoll", "messungen",

        "statistik", "statistiken"]

    static let negations: Set<String> = Set(["don", "dont", "not", "no", "never", "without"]).union(germanNegations)

    static let germanNegations: Set<String> = ["kein", "keine", "keinen", "keiner", "keines", "keinem", "nicht",

        "nie", "niemals", "ohne"]

    static func isBuildRequest(_ words: PromptWords) -> Bool {
        let all = words.all
        guard let object = all.firstIndex(where: isObject) else { return false }
        let phrase = words.phraseStart(newObjectPhrases)
        let verb = all.firstIndex(where: buildVerbs.contains)
        guard phrase != nil || verb != nil else { return false }
        let start = max(0, min(verb ?? object, phrase ?? object, object) - 3)
        if all[start...object].contains(where: negations.contains) { return false }
        return !isQuestion(words)
    }

    static func isQuestion(_ words: PromptWords) -> Bool {
        guard let first = words.all.first else { return false }
        let forMe = words.all.contains { ["me", "mir", "uns", "us"].contains($0) }
        if modalWords.contains(first) { return !forMe }
        if questionStarts.contains(first) { return true }
        guard words.isQuestion else { return false }
        let lead = words.all.prefix { politeWords.contains($0) }.count
        return !(lead < words.all.count && buildVerbs.contains(words.all[lead]))
    }

    static let germanArticles: Set<String> = ["die", "der", "das", "den", "dem", "des", "mein", "meine", "meinen"]

    static let modalWords: Set<String> = Set(["can", "could", "would", "will"]).union(germanModalWords)

    static let germanModalWords: Set<String> = ["kannst", "kann", "konntest", "konnen", "willst"]
    static let questionStarts: Set<String> = Set(["how", "what", "whats", "why", "when", "where", "which", "who",
        "is", "are", "do", "does", "did"]).union(germanQuestionStarts)
    static let germanQuestionStarts: Set<String> = ["wie", "was", "warum", "wann", "wo", "welche", "welcher",
        "welches", "wer", "ist", "sind", "gibt", "hast", "habe"]

    static func isObject(_ word: String) -> Bool {
        objects.contains(word) || (word.count > 6 && (word.hasSuffix("widget") || word.hasSuffix("miniapp")))
    }

    static let objects: Set<String> = Set(["app", "apps", "miniapp", "miniapps", "widget", "widgets", "dashboard",

        "complication", "tracker"]).union(germanObjects)

    static let germanObjects: Set<String> = ["komplikation"]
    static let buildVerbs: Set<String> = Set(["build", "create", "make", "generate", "design", "add"]).union(germanBuildVerbs)
    static let germanBuildVerbs: Set<String> = ["bau", "baue", "bauen", "baust", "erstell", "erstelle", "erstellen",
        "erstellst", "mach", "mache", "machen", "machst", "generier", "generiere", "generieren", "entwirf",
        "entwerfen", "anlegen", "hinzufugen"]
    static let newObjectPhrases = ["new mini app", "new miniapp", "new app", "new widget", "another mini app",
        "another widget"] + germanNewObjectPhrases
    static let germanNewObjectPhrases: [String] = ["neue mini app", "neue miniapp", "neue app", "neues widget",
        "neuen widget", "neuer widget", "neues mini app"]

    static let changeVerbs: Set<String> = Set(["change", "edit", "update", "modify", "adjust", "rename", "redesign"]).union(germanChangeVerbs)

    static let germanChangeVerbs: Set<String> = ["andere", "andern", "anderst", "bearbeite", "bearbeiten",

        "aktualisiere", "aktualisieren", "passe", "anpassen", "benenne", "uberarbeite"]

    static let politeWords: Set<String> = Set(["please", "pls", "can", "could", "would", "you", "hey", "orbit", "now"]).union(germanPoliteWords)

    static let germanPoliteWords: Set<String> = ["bitte", "kannst", "konntest", "du", "mal", "jetzt"]
    static let deleteVerbs: Set<String> = Set(["delete", "remove", "trash", "uninstall", "erase"]).union(germanDeleteVerbs)
    static let germanDeleteVerbs: Set<String> = ["losch", "losche", "loschen", "loscht", "entferne", "entfernen",
        "entfern"]
    static let openVerbs: Set<String> = Set(["open", "launch"]).union(germanOpenVerbs)
    static let germanOpenVerbs: Set<String> = ["offne", "offnen"]

    static func managementAction(in words: PromptWords) -> (action: MiniAppAction, verbIndex: Int)? {
        let lead = words.all.prefix { politeWords.contains($0) }.count
        if lead < words.all.count {
            let verb = words.all[lead]
            if deleteVerbs.contains(verb) { return (.delete, lead) }
            if openVerbs.contains(verb) { return (.open, lead) }
        }
        if let index = words.phraseIndex("get rid of") { return (.delete, index + 2) }
        if words.all.count <= 6, let last = words.all.last, let first = words.all.first, !questionWords.contains(first) {
            if ["loschen", "entfernen"].contains(last) { return (.delete, -1) }
            if last == "offnen" { return (.open, -1) }
        }
        return nil
    }

    static let questionWords: Set<String> = Set(["how", "what", "why", "when", "where", "which", "who", "can"]).union(germanQuestionWords)

    static let germanQuestionWords: Set<String> = ["wie", "was", "warum", "wann", "wo", "welche", "welcher",

        "welches", "wer", "kann"]
}

struct PromptWords {
    let all: [String]
    let isQuestion: Bool

    init(_ text: String) {
        isQuestion = text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
        all = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .reduce(into: [String]()) { words, word in
                if word == "app" || word == "apps", words.last == "mini" {
                    words[words.count - 1] = "mini\(word)"
                } else {
                    words.append(word)
                }
            }
    }

    var phrase: String { " " + all.joined(separator: " ") + " " }

    func phraseStart(_ phrases: [String]) -> Int? {
        phrases.compactMap { phraseIndex($0.replacingOccurrences(of: "mini app", with: "miniapp")) }.min()
    }

    func phraseIndex(_ phrase: String) -> Int? {
        let parts = phrase.split(separator: " ").map(String.init)
        guard parts.count <= all.count else { return nil }
        return (0...(all.count - parts.count)).first { Array(all[$0..<($0 + parts.count)]) == parts }
    }

    func firstIndex(in set: Set<String>, within limit: Int) -> Int? {
        all.prefix(limit).firstIndex(where: set.contains)
    }

    func remainder(afterVerbAt index: Int) -> [String] {
        let rest = index < 0 ? Array(all.dropLast()) : Array(all.dropFirst(index + 1))
        return rest.filter { !MiniAppResolver.fillers.contains($0) && !PromptRouter.politeWords.contains($0) }
    }
}

enum MiniAppResolver {
    static let fillers: Set<String> = Set(["the", "a", "an", "my", "this", "that", "app", "apps", "miniapp",
        "miniapps", "widget", "widgets", "mini", "called", "named", "please", "for", "me", "now", "again", "so",
        "to", "with"]).union(germanFillers)
    static let germanFillers: Set<String> = ["die", "der", "das", "den", "dem", "des", "ein", "eine", "einen",
        "mein", "meine", "meinen", "diese", "diesen", "dieses", "bitte", "mal", "mir", "namens", "jetzt", "wieder",
        "doch", "loschen", "entfernen", "offnen", "starten", "dass", "zu", "mit"]

    static func resolve(_ query: String, in apps: [MiniAppRef], phrase: Bool = false, minimumScore: Int = 1) -> MiniAppTarget {
        let words = PromptWords(query).all.filter { !fillers.contains($0) }
        let display = query.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !words.isEmpty, !apps.isEmpty else { return .none(display) }
        let scored = apps.map { app -> (app: MiniAppRef, score: Int) in
            (app, phrase ? phraseScore(words, app) : score(words, app))
        }
        let best = scored.map(\.score).max() ?? 0
        guard best >= max(1, minimumScore) else { return .none(display) }
        let matches = scored.filter { $0.score == best }.map(\.app)
        return matches.count == 1 ? .one(matches[0]) : .several(matches)
    }

    static func score(_ query: [String], _ app: MiniAppRef) -> Int {
        let names = nameWords(app)
        let joined = query.joined()
        if names.contains(where: { $0.joined() == joined }) { return 3 }
        let words = Set(names.flatMap { $0 })
        if query.allSatisfy({ word in words.contains { similar(word, $0) } }) { return 2 }
        let queryTopics = Set(query.flatMap(topics))
        if !queryTopics.isEmpty, !queryTopics.isDisjoint(with: words.flatMap(topics)) { return 1 }
        return 0
    }

    static func phraseScore(_ query: [String], _ app: MiniAppRef) -> Int {
        let names = nameWords(app).filter { !$0.isEmpty && query.count >= $0.count }
        if names.contains(where: { zip(query, $0).allSatisfy { similar($0, $1) } }) { return 2 }
        let sameTopic = names.contains { name in
            zip(query, name).allSatisfy { a, b in similar(a, b) || !Set(topics(a)).isDisjoint(with: topics(b)) }
        }
        return sameTopic ? 1 : 0
    }

    static func nameWords(_ app: MiniAppRef) -> [[String]] {
        [app.name, app.id].map { PromptWords($0).all.filter { !fillers.contains($0) } }.filter { !$0.isEmpty }
    }

    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        if min(a.count, b.count) >= 4, abs(a.count - b.count) <= 3, a.hasPrefix(b) || b.hasPrefix(a) { return true }
        return min(a.count, b.count) >= 5 && abs(a.count - b.count) <= 1 && distance(a, b) <= 1
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var previous = row[0]
            row[0] = i
            for j in 1...max(b.count, 1) where !b.isEmpty {
                let current = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = current
            }
        }
        return row[b.count]
    }

    static func topics(_ word: String) -> [String] {
        DataTopic.all.enumerated().compactMap { index, topic in
            topic.allTerms.contains { $0 == word || (word.count >= 5 && word.hasPrefix($0) && $0.count >= 5) } ? "\(index)" : nil
        }
    }
}
