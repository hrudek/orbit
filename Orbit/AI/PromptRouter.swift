import Foundation

/// A mini-app the router can name: its id and its display name.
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

/// Which mini-apps a name in a request points at.
enum MiniAppTarget: Equatable, Sendable {
    case one(MiniAppRef)
    /// Several fit equally well; the user picks.
    case several([MiniAppRef])
    /// Nothing fits; carries the name as the user wrote it.
    case none(String)
}

/// What to do with an existing mini-app. Nothing here acts on its own: a delete always waits for the
/// user's confirmation in the app.
enum MiniAppAction: String, Equatable, Sendable {
    /// `restore` brings back an app deleted on this phone, as it was.
    case delete, open, restore
}

/// What a prompt asks for.
enum PromptIntent: Equatable, Sendable {
    /// A question or chat: the model answers, reading data through tools. It may still choose to build when
    /// the request turns out to be explicit after all.
    case answer
    /// An explicit request for a new mini-app.
    case build
    /// An explicit request to change this existing mini-app.
    case change(MiniAppRef)
    /// An explicit command for an existing mini-app.
    case manage(MiniAppAction, MiniAppTarget)
    /// A command Orbit answers itself: deleting Health data, deleting everything, deleting nothing.
    case reply(ChatNotice)
    /// Adding, deleting, opening or pinning a shortcut to another app; a delete waits for confirmation.
    case shortcut(ShortcutCommand)
}

/// Fixed answers to commands the chat does not carry out.
enum ChatNotice: Equatable, Sendable {
    /// "delete my sleep data": Orbit only reads Health data.
    case healthData
    /// "delete all apps".
    case bulkDelete
    /// "lösche nichts".
    case nothing

    func text(german: Bool) -> String {
        switch (self, german) {
        case (.healthData, false):
            "I can’t delete Health data from the chat – Orbit only reads it. You can manage and delete it in the Health app."
        case (.healthData, true):
            "Health-Daten kann ich im Chat nicht löschen – Orbit liest sie nur. Verwalten und löschen kannst du sie in der Health-App."
        case (.bulkDelete, false):
            "I can only delete one app at a time. To remove several, use the Apps screen."
        case (.bulkDelete, true):
            "Ich kann immer nur eine App löschen. Mehrere entfernst du im Apps-Bildschirm."
        case (.nothing, false):
            "Okay, nothing deleted."
        case (.nothing, true):
            "Okay, ich lösche nichts."
        }
    }
}

/// The cheap first pass over a prompt: explicit phrases in English and German. Only an explicit request
/// builds, changes, deletes or opens a mini-app; everything else is a question for the chat.
enum PromptRouter {
    /// `shortcuts`: the stored shortcuts, so "delete Spotify" finds one when no mini-app has that name.
    /// `deleted`: apps deleted on this phone, for "stell Schritte wieder her".
    static func intent(of prompt: String, apps: [MiniAppRef], shortcuts: [MiniAppRef] = [],
                       deleted: [MiniAppRef] = []) -> PromptIntent {
        let words = PromptWords(prompt)
        guard !words.all.isEmpty else { return .answer }
        if let query = restoreQuery(in: words) {
            return .manage(.restore, MiniAppResolver.resolve(query.joined(separator: " "), in: deleted, minimumScore: 1))
        }
        // Before building and deleting: "füge einen Shortcut zu der T3 Code-App hinzu" names an app, but builds none.
        if let command = ShortcutRouter.command(in: prompt) { return .shortcut(command) }
        if let action = managementAction(in: words) {
            let rest = action.verbIndex < 0 ? Array(words.all.dropLast()) : Array(words.all.dropFirst(action.verbIndex + 1))
            // "lösche die Mail von Max", "open my latest email": not a mini-app; the chat answers, through Executor.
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

    /// The words ask about a shortcut's icon, so the chat with its tools takes them: "entferne das App-Icon von
    /// Halide", "remove the icon from Halide", or an icon and a shortcut's name ("remove Halide icon", "lösche
    /// Halides Icon"). "Delete Icon Gallery" names no icon phrase and no shortcut.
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
        // "Halide's" is "halide s", "Halides" the name and an s.
        let others = words.filter { !icons.contains($0) && $0 != "s" && !["shortcut", "shortcuts", "verknupfung"].contains($0) }
        let windows = others.indices.flatMap { start in
            (start..<others.count).map { others[start...$0].joined() }
        }
        return shortcuts.contains { shortcut in
            let name = PromptWords(shortcut.name).all.joined()
            return !name.isEmpty && windows.contains { $0 == name || $0 == name + "s" }
        }
    }

    /// The words, without articles, are exactly the name of an existing app or shortcut ("delete App Icons").
    static func namesExactly(_ words: [String], _ refs: [MiniAppRef]) -> Bool {
        let articles: Set<String> = ["the", "a", "an", "my", "die", "der", "das", "den", "dem", "des", "mein", "meine", "meinen"]
        let bare = words.filter { !articles.contains($0) }
        return refs.contains { PromptWords($0.name).all == bare }
    }

    /// The words explicitly name an app ("Schlaf-App", "the sleep app", "Schritte-Widget"): then the same topic in
    /// the other language may find it ("Lösche die Schlaf-App" finds "Sleep"). A bare topic needs the name or id.
    static func namesApp(_ words: [String]) -> Bool {
        words.contains { word in
            ["app", "apps", "miniapp", "miniapps", "widget", "widgets", "anwendung"].contains(word)
                || (word.count > 6 && (word.hasSuffix("widget") || word.hasSuffix("miniapp")))
        }
    }

    /// The words name something in the person's online services rather than a mini-app: an e-mail, a message,
    /// an event, a file, an issue. Such commands go to the chat, which reaches them through Executor.
    static func namesServiceItem(_ words: [String]) -> Bool {
        words.contains { word in
            serviceItems.contains(word) || (word.count > 5 && serviceEndings.contains { word.hasSuffix($0) })
        }
    }

    static let serviceItems: Set<String> = [
        "mail", "mails", "email", "emails", "inbox", "posteingang", "nachricht", "nachrichten", "message", "messages",
        "draft", "drafts", "entwurf", "entwurfe", "thread", "threads", "newsletter", "anhang", "attachment", "attachments",
        "event", "events", "termin", "termine", "meeting", "meetings", "einladung", "invite", "invitation",
        "file", "files", "datei", "dateien", "document", "documents", "dokument", "dokumente", "ordner", "folder",
        "issue", "issues", "ticket", "tickets", "pr", "repo", "repository", "kommentar", "comment", "comments",
        "notiz", "notizen", "note", "notes", "aufgabe", "aufgaben", "task", "tasks", "todo", "todos",
        "kontakt", "kontakte", "contact", "contacts", "gmail", "github", "slack", "linear", "notion", "drive",
    ]

    /// German compounds: "Rechnungsmail", "Teammeeting", "Projektordner".
    static let serviceEndings = ["mail", "mails", "nachricht", "nachrichten", "termin", "meeting", "datei", "ordner"]

    /// A delete that is not about one mini-app: Health data ("my sleep data", "Schlafdaten", "step count"),
    /// everything, or nothing.
    static func deleteNotice(_ words: [String]) -> ChatNotice? {
        if words.contains(where: { ["nothing", "nichts"].contains($0) }) { return .nothing }
        if words.contains(where: { word in
            dataWords.contains(word) || dataEndings.contains { word.count > $0.count + 2 && word.hasSuffix($0) }
        }) { return .healthData }
        if words.contains(where: { ["all", "alle", "allen", "alles", "everything", "every"].contains($0) }) { return .bulkDelete }
        return nil
    }

    /// Words that name data rather than a mini-app.
    static let dataWords: Set<String> = ["data", "daten", "count", "history", "verlauf", "werte", "eintrage", "entries",
                                         "records", "samples", "messwerte"]

    /// German compounds ending in these name data too: "Kalendereinträge", "Schlafwerte", "Schrittezahl".
    static let dataEndings: [String] = ["daten", "werte", "verlauf", "eintrage", "eintraege", "termine", "aufzeichnungen",
                                        "aufzeichnung", "phasen", "dauer", "zahl", "historie", "protokoll", "messungen",
                                        "statistik", "statistiken"]

    /// "don't", "no", "keine", "nicht": a build or command they precede is not one. "don't" splits into "don t".
    static let negations: Set<String> = ["don", "dont", "not", "no", "never", "without", "kein", "keine", "keinen", "keiner",
                                         "keines", "keinem", "nicht", "nie", "niemals", "ohne"]

    // MARK: Build

    /// "build me an app", "make a widget", "erstelle eine Mini-App", "neue Mini-App", "Schlaf-Widget bauen".
    static func isBuildRequest(_ words: PromptWords) -> Bool {
        let all = words.all
        guard let object = all.firstIndex(where: isObject) else { return false }
        let phrase = words.phraseStart(newObjectPhrases)
        let verb = all.firstIndex(where: buildVerbs.contains)
        guard phrase != nil || verb != nil else { return false }
        // "don't build an app", "Bau keine App", "Ich will keine neue App".
        let start = max(0, min(verb ?? object, phrase ?? object, object) - 3)
        if all[start...object].contains(where: negations.contains) { return false }
        return !isQuestion(words)
    }

    /// A question about building is answered, not built: "how do I make a widget?", "what apps can you build?",
    /// "gibt es eine App für …?". A polite request for me still builds: "Can you build me a widget?".
    static func isQuestion(_ words: PromptWords) -> Bool {
        guard let first = words.all.first else { return false }
        let forMe = words.all.contains { ["me", "mir", "uns", "us"].contains($0) }
        if modalWords.contains(first) { return !forMe }
        if questionStarts.contains(first) { return true }
        guard words.isQuestion else { return false }
        let lead = words.all.prefix { politeWords.contains($0) }.count
        return !(lead < words.all.count && buildVerbs.contains(words.all[lead]))
    }

    static let modalWords: Set<String> = ["can", "could", "would", "kannst", "kann", "konntest", "konnen", "will", "willst"]
    static let questionStarts: Set<String> = [
        "how", "what", "whats", "why", "when", "where", "which", "who", "is", "are", "do", "does", "did",
        "wie", "was", "warum", "wann", "wo", "welche", "welcher", "welches", "wer", "ist", "sind", "gibt", "hast", "habe",
    ]

    static func isObject(_ word: String) -> Bool {
        objects.contains(word) || (word.count > 6 && (word.hasSuffix("widget") || word.hasSuffix("miniapp")))
    }

    static let objects: Set<String> = ["app", "apps", "miniapp", "miniapps", "widget", "widgets", "dashboard", "komplikation",
                                       "complication", "tracker"]
    static let buildVerbs: Set<String> = [
        "build", "create", "make", "generate", "design", "add",
        "bau", "baue", "bauen", "baust", "erstell", "erstelle", "erstellen", "erstellst", "mach", "mache", "machen", "machst",
        "generier", "generiere", "generieren", "entwirf", "entwerfen", "anlegen", "hinzufugen",
    ]
    /// "new mini-app" and friends; mini-app arrives as "mini app" after splitting at the hyphen.
    static let newObjectPhrases = [
        "new mini app", "new miniapp", "new app", "new widget", "another mini app", "another widget",
        "neue mini app", "neue miniapp", "neue app", "neues widget", "neuen widget", "neuer widget", "neues mini app",
    ]

    // MARK: Change

    static let changeVerbs: Set<String> = [
        "change", "edit", "update", "modify", "adjust", "rename", "redesign",
        "andere", "andern", "anderst", "bearbeite", "bearbeiten", "aktualisiere", "aktualisieren", "passe", "anpassen",
        "benenne", "uberarbeite",
    ]

    // MARK: Delete and open

    /// Polite openings before an imperative: "please", "can you", "kannst du bitte".
    static let politeWords: Set<String> = ["please", "pls", "can", "could", "would", "you", "bitte", "kannst", "konntest",
                                           "du", "mal", "hey", "orbit", "now", "jetzt"]
    static let deleteVerbs: Set<String> = ["delete", "remove", "trash", "uninstall", "erase",
                                           "losch", "losche", "loschen", "loscht", "entferne", "entfernen", "entfern"]
    static let openVerbs: Set<String> = ["open", "launch", "offne", "offnen"]

    /// Delete and open count only as an imperative near the start ("delete the sleep app", "bitte lösche
    /// Schritte", "remove Steps"), or as "get rid of …"; "how do I delete an app?" stays a question.
    static func managementAction(in words: PromptWords) -> (action: MiniAppAction, verbIndex: Int)? {
        let lead = words.all.prefix { politeWords.contains($0) }.count
        if lead < words.all.count {
            let verb = words.all[lead]
            if deleteVerbs.contains(verb) { return (.delete, lead) }
            if openVerbs.contains(verb) { return (.open, lead) }
        }
        if let index = words.phraseIndex("get rid of") { return (.delete, index + 2) }
        // German puts the verb last: "die Schlaf-App löschen", "Schritte öffnen".
        if words.all.count <= 6, let last = words.all.last, let first = words.all.first, !questionWords.contains(first) {
            if ["loschen", "entfernen"].contains(last) { return (.delete, -1) }
            if last == "offnen" { return (.open, -1) }
        }
        return nil
    }

    /// "restore Schritte", "stell Schritte wieder her", "Schritte wiederherstellen", "hol Schritte zurück",
    /// "bring Schritte back", "installiere Schritte wieder", "reinstall Schritte": the name, without the verb's
    /// words and articles. nil for anything else, also for a question ("wie stelle ich … wieder her?").
    static func restoreQuery(in words: PromptWords) -> [String]? {
        let lead = words.all.prefix { politeWords.contains($0) }.count
        let rest = Array(words.all.dropFirst(lead))
        guard let first = rest.first, let last = rest.last, !questionWords.contains(first) else { return nil }
        let matches = ["restore", "undelete", "reinstall", "wiederherstellen"].contains(first)
            || (["stell", "stelle"].contains(first) && rest.contains("wieder") && last == "her")
            || (["wiederherstellen", "zuruckholen"].contains(last) && rest.count <= 6)
            || (["hol", "hole"].contains(first) && last == "zuruck")
            || (["bring", "get"].contains(first) && last == "back")
            || (["installiere", "install"].contains(first) && ["wieder", "again"].contains(last))
        // "restore the previous version of Schritte" is the app's own history, not a deleted app.
        guard matches, !rest.contains(where: ["version", "versionen", "previous", "vorherige", "fruhere", "alte"].contains)
        else { return nil }
        let filler: Set<String> = ["restore", "undelete", "reinstall", "wiederherstellen", "stell", "stelle", "wieder", "her",
                                   "zuruckholen", "zuruck", "hol", "hole", "bring", "get", "back", "installiere", "install",
                                   "again", "the", "my", "die", "der", "das", "den", "meine", "mein", "meinen", "geloschte",
                                   "geloschten", "deleted", "please", "bitte"]
        let query = rest.filter { !filler.contains($0) }
        return query.isEmpty ? nil : query
    }

    static let questionWords: Set<String> = ["how", "what", "why", "when", "where", "which", "who", "wie", "was", "warum",
                                             "wann", "wo", "welche", "welcher", "welches", "wer", "kann", "can"]
}

/// A prompt as lowercase words without diacritics: "Lösche die Schlaf-App!" is `losche die schlaf app`.
struct PromptWords {
    let all: [String]
    /// The prompt ends with a question mark.
    let isQuestion: Bool

    init(_ text: String) {
        isQuestion = text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
        all = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            // "Mini-App" and "MiniApp" read the same.
            .reduce(into: [String]()) { words, word in
                if word == "app" || word == "apps", words.last == "mini" {
                    words[words.count - 1] = "mini\(word)"
                } else {
                    words.append(word)
                }
            }
    }

    var phrase: String { " " + all.joined(separator: " ") + " " }

    func containsPhrase(_ phrases: [String]) -> Bool {
        phraseStart(phrases) != nil
    }

    /// The word index where the first of `phrases` starts ("mini app" counts as the one word "miniapp").
    func phraseStart(_ phrases: [String]) -> Int? {
        phrases.compactMap { phraseIndex($0.replacingOccurrences(of: "mini app", with: "miniapp")) }.min()
    }

    /// The word index where `phrase` starts.
    func phraseIndex(_ phrase: String) -> Int? {
        let parts = phrase.split(separator: " ").map(String.init)
        guard parts.count <= all.count else { return nil }
        return (0...(all.count - parts.count)).first { Array(all[$0..<($0 + parts.count)]) == parts }
    }

    func firstIndex(in set: Set<String>, within limit: Int) -> Int? {
        all.prefix(limit).firstIndex(where: set.contains)
    }

    /// The words that name the target: after the verb (or all of them when the verb ends the sentence,
    /// `index` -1), without articles, polite words, the verbs and "app"/"widget".
    func remainder(afterVerbAt index: Int) -> [String] {
        let rest = index < 0 ? Array(all.dropLast()) : Array(all.dropFirst(index + 1))
        return rest.filter { !MiniAppResolver.fillers.contains($0) && !PromptRouter.politeWords.contains($0) }
    }
}

/// Finds the mini-app a name points at: exact name or id first, then names whose words all match (prefixes,
/// one typo), then the same topic in the other language ("sleep" finds "Schlaf").
enum MiniAppResolver {
    static let fillers: Set<String> = [
        "the", "a", "an", "my", "this", "that", "app", "apps", "miniapp", "miniapps", "widget", "widgets", "mini", "called",
        "named", "please", "for", "me", "now", "again",
        "die", "der", "das", "den", "dem", "des", "ein", "eine", "einen", "mein", "meine", "meinen", "diese", "diesen",
        "dieses", "bitte", "mal", "mir", "namens", "jetzt", "wieder", "doch", "loschen", "entfernen", "offnen", "starten",
        "so", "dass", "zu", "to", "with", "mit",
    ]

    /// `phrase`: the query may go on after the name ("change Sleep to show deep sleep"); then a name only
    /// counts when its words open the query.
    /// `minimumScore` 2: only a name or id counts, never the same topic alone (deleting).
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

    /// 3: the whole name or id; 2: every query word matches a word of the name or id; 1: same topic.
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

    /// For "change Sleep to …": the name's words must open the query, in either language ("Sleep" for "Schlaf").
    static func phraseScore(_ query: [String], _ app: MiniAppRef) -> Int {
        let names = nameWords(app).filter { !$0.isEmpty && query.count >= $0.count }
        if names.contains(where: { zip(query, $0).allSatisfy { similar($0, $1) } }) { return 2 }
        let sameTopic = names.contains { name in
            zip(query, name).allSatisfy { a, b in similar(a, b) || !Set(topics(a)).isDisjoint(with: topics(b)) }
        }
        return sameTopic ? 1 : 0
    }

    /// The name's and the id's words, each without fillers.
    static func nameWords(_ app: MiniAppRef) -> [[String]] {
        [app.name, app.id].map { PromptWords($0).all.filter { !fillers.contains($0) } }.filter { !$0.isEmpty }
    }

    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        // An inflection ("Schritt", "Kalenders"), not a compound ("Kalendereinträge"): at most 3 letters more.
        if min(a.count, b.count) >= 4, abs(a.count - b.count) <= 3, a.hasPrefix(b) || b.hasPrefix(a) { return true }
        return min(a.count, b.count) >= 5 && abs(a.count - b.count) <= 1 && distance(a, b) <= 1
    }

    /// Levenshtein distance, for one typo.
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

    /// The data topics a word names, in either language.
    static func topics(_ word: String) -> [String] {
        DataTopic.all.enumerated().compactMap { index, topic in
            topic.terms.contains { $0 == word || (word.count >= 5 && word.hasPrefix($0) && $0.count >= 5) } ? "\(index)" : nil
        }
    }
}
