import Foundation

struct ShortcutCommand: Equatable, Sendable {
    enum Action: String, Sendable, CaseIterable {
        case add, edit, delete, open, pin, unpin
    }

    var action: Action
    var name: String
    var url: String?
    var shortcutName: String?
    var newName: String?
    var icon: String?
    var color: String?
    var pin = false

    init(action: Action, name: String, url: String? = nil, shortcutName: String? = nil, newName: String? = nil,
         icon: String? = nil, color: String? = nil, pin: Bool = false) {
        self.action = action
        self.name = name
        self.url = url
        self.shortcutName = shortcutName
        self.newName = newName
        self.icon = icon
        self.color = color
        self.pin = pin
    }

    init?(arguments: JSONValue) {
        func text(_ key: String) -> String? {
            guard let value = arguments[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
                return nil
            }
            return value
        }
        guard let action = text("action").flatMap(Action.init(rawValue:)) else { return nil }
        let name = text("name") ?? text("new_name") ?? text("shortcut_name") ?? ""
        guard !name.isEmpty || text("url") != nil else { return nil }
        self.init(action: action, name: name, url: text("url"), shortcutName: text("shortcut_name"), newName: text("new_name"),
                  icon: text("icon"), color: text("color"), pin: arguments["pin"]?.bool ?? text("pin").map(ShortcutRouter.isPinPlace) ?? false)
    }

    static let tool = ChatTool(
        name: "manage_shortcut",
        description: "Adds, edits or deletes a shortcut on Orbit's Apps screen that opens another installed app, or pins one to the Library, the first screen. Adding needs no confirmation; Orbit asks the person to confirm a delete.",
        parameters: ["type": "object", "properties": [
            "action": ["type": "string", "enum": ["add", "edit", "delete", "pin", "unpin"]],
            "name": ["type": "string", "description": "The app's name, e.g. T3 Code or Spotify; for edit and delete the shortcut's current name"],
            "url": ["type": "string", "description": "Only when the person gave a link or URL scheme (spotify://, https://…). Never invent one: Orbit fills in known apps itself."],
            "shortcut_name": ["type": "string", "description": "Only when the person names a shortcut in the Shortcuts app that opens the app; never for a known app"],
            "new_name": ["type": "string", "description": "edit: the new display name"],
            "icon": ["type": "string", "description": "Only when the person asks for a specific icon: an SF Symbol name or one emoji. Leave it out otherwise, so the app's real icon shows."],
            "color": ["type": "string", "description": "red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray or #RRGGBB"],
            "pin": ["type": "string", "enum": ["library"], "description": "add: also pin it to the Library, only when the person asks"],
        ], "required": ["action", "name"]])
}

enum ShortcutPlan: Equatable, Sendable {
    case add(AppShortcut, pin: Bool)
    case exists(AppShortcut, pin: Bool)
    case update(AppShortcut)
    case confirmDelete(AppShortcut)
    case open(AppShortcut)
    case pin(PinRef, name: String)
    case unpin(PinRef, name: String)
    case notFound(String)
    case unknownApp(AppShortcut, pin: Bool)
    case badLink(String)
}

enum ShortcutPlanner {
    static func plan(_ command: ShortcutCommand, shortcuts: [AppShortcut], miniApps: [MiniAppRef]) -> ShortcutPlan {
        var command = command
        if let runs = command.shortcutName, ShortcutCatalog.key(runs) == ShortcutCatalog.key(command.name),
           ShortcutCatalog.entry(exactly: runs) != nil {
            command.shortcutName = nil
        }
        switch command.action {
        case .add:
            if command.url == nil, command.shortcutName == nil, let existing = find(command.name, in: shortcuts) {
                return .exists(existing, pin: command.pin)
            }
            return make(command, existing: shortcuts)
        case .edit:
            guard let existing = find(command.name, in: shortcuts) else { return .notFound(command.name) }
            return edit(existing, with: command)
        case .delete:
            guard let existing = find(command.name, in: shortcuts) else { return .notFound(command.name) }
            return .confirmDelete(existing)
        case .open:
            guard let existing = find(command.name, in: shortcuts) else { return .notFound(command.name) }
            return .open(existing)
        case .pin, .unpin:
            let pinned: (PinRef, String)?
            if let shortcut = find(command.name, in: shortcuts) {
                pinned = (.shortcut(shortcut.id), shortcut.name)
            } else if case .one(let app) = MiniAppResolver.resolve(command.name, in: miniApps, minimumScore: 2) {
                pinned = (.miniApp(app.id), app.name)
            } else {
                pinned = nil
            }
            if let pinned {
                let (ref, name) = pinned
                return command.action == .pin ? .pin(ref, name: name) : .unpin(ref, name: name)
            }
            guard command.action == .pin else { return .notFound(command.name) }
            var add = command
            add.action = .add
            add.pin = true
            return make(add, existing: shortcuts)
        }
    }

    static func find(_ name: String, in shortcuts: [AppShortcut]) -> AppShortcut? {
        let refs = shortcuts.map { MiniAppRef(id: $0.id, name: $0.name) }
        if case .one(let ref) = MiniAppResolver.resolve(name, in: refs, minimumScore: 2) {
            return shortcuts.first { $0.id == ref.id }
        }
        let key = ShortcutCatalog.key(name)
        if !key.isEmpty, let match = shortcuts.first(where: { ShortcutCatalog.key($0.name) == key }) {
            return match
        }
        if let entry = ShortcutCatalog.entry(named: name) {
            return shortcuts.first { $0.catalogID == entry.id }
        }
        return nil
    }

    static func make(_ command: ShortcutCommand, existing: [AppShortcut]) -> ShortcutPlan {
        let ids = Set(existing.map(\.id))
        let typedName = displayName(command.name)
        var shortcut: AppShortcut
        var known = true
        if let link = command.url {
            guard let url = AppShortcut.link(link) else { return .badLink(link) }
            let entry = ShortcutCatalog.entry(for: url)
            let name = typedName.isEmpty ? (entry?.name ?? url.host() ?? url.scheme ?? link) : typedName
            shortcut = AppShortcut(id: AppShortcut.makeID(name: name, existing: ids), name: name,
                                   icon: entry?.symbol ?? AppShortcut.defaultIcon, tint: entry?.tint ?? .named(.blue),
                                   target: .url(link), catalogID: entry?.id)
        } else if let runs = command.shortcutName {
            let name = typedName.isEmpty ? runs : typedName
            let entry = ShortcutCatalog.entry(named: name)
            shortcut = AppShortcut(id: AppShortcut.makeID(name: name, existing: ids), name: name,
                                   icon: entry?.symbol ?? AppShortcut.defaultIcon, tint: entry?.tint ?? .named(.blue),
                                   target: .shortcut(runs))
        } else if let entry = ShortcutCatalog.entry(named: command.name) {
            shortcut = entry.shortcut(id: AppShortcut.makeID(name: entry.name, existing: ids))
        } else {
            guard !typedName.isEmpty else { return .notFound(command.name) }
            shortcut = AppShortcut(id: AppShortcut.makeID(name: typedName, existing: ids), name: typedName,
                                   target: .shortcut(typedName))
            known = false
        }
        apply(command, to: &shortcut)
        return known ? .add(shortcut, pin: command.pin) : .unknownApp(shortcut, pin: command.pin)
    }

    static func edit(_ existing: AppShortcut, with command: ShortcutCommand) -> ShortcutPlan {
        var shortcut = existing
        if let link = command.url {
            guard AppShortcut.link(link) != nil else { return .badLink(link) }
            shortcut.target = .url(link)
        } else if let runs = command.shortcutName {
            shortcut.target = .shortcut(runs)
        }
        if let newName = command.newName.map(displayName), !newName.isEmpty {
            shortcut.name = newName
        }
        apply(command, to: &shortcut)
        return .update(shortcut)
    }

    private static func apply(_ command: ShortcutCommand, to shortcut: inout AppShortcut) {
        if let icon = AppShortcut.validIcon(command.icon) {
            shortcut.icon = icon
            shortcut.usesOwnIcon = true
        }
        if let color = command.color.flatMap({ try? MiniAppColor(string: $0.lowercased()) }) {
            shortcut.tint = color
        }
    }

    static func displayName(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard trimmed == trimmed.lowercased() else { return trimmed }
        return trimmed.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

enum ShortcutRouter {
    /// `known` are the person's apps and shortcuts: without a place, "pin X" is a command only for one of them or a catalog app.
    static func command(in text: String, known: [MiniAppRef] = []) -> ShortcutCommand? {
        let (link, rest) = extractLink(text)
        let tokens = rest.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let words = tokens.map(fold)
        guard !words.isEmpty || link != nil else { return nil }
        if let first = words.first, PromptRouter.questionStarts.contains(first) || ["how", "wie"].contains(first) { return nil }
        if words.contains(where: PromptRouter.negations.contains) { return nil }
        let hasNoun = words.contains(where: isNoun)
        let nouns = words.indices.filter { earlierPlaces.contains(words[$0]) || isLibraryPlace(at: $0, in: words) }
        // With its articles: "meiner Bibliothek".
        var places = Set(nouns.flatMap { ($0 - words[..<$0].reversed().prefix(while: libraryArticles.contains).count)...$0 })
        let place = !places.isEmpty
        let pinPlaces = places.filter { !isSource(at: $0, in: words) }
        // "in die Bibliothek legen", unlike the app "Koffer packen".
        let laid = nouns.map { $0 + 1 }.filter { words.indices.contains($0) && layWords.contains(words[$0]) }
        places.formUnion(laid)
        let lead = words.prefix { PromptRouter.politeWords.contains($0) }.count
        let verb = lead < words.count ? words[lead] : nil
        let last = words.last
        let name = nameWords(tokens: tokens, words: words, places: places, known: known)

        func make(_ action: ShortcutCommand.Action, pin: Bool = false) -> ShortcutCommand? {
            guard !name.isEmpty || (action == .add && link != nil) else { return nil }
            return ShortcutCommand(action: action, name: name, url: action == .add ? link : nil, pin: pin)
        }

        if let verb, unpinVerbs.contains(verb) { return make(.unpin) }
        if place, let verb, PromptRouter.deleteVerbs.contains(verb), words.contains(where: fromWords.contains) {
            return make(.unpin)
        }
        if hasNoun {
            if PromptRouter.namesIcon(words, shortcuts: []) { return nil }
            if let verb, PromptRouter.deleteVerbs.contains(verb) { return make(.delete) }
            if let last, ["loschen", "entfernen"].contains(last), words.count <= 7 { return make(.delete) }
            if let verb, PromptRouter.openVerbs.contains(verb) { return make(.open) }
        }
        let adds = words.contains(where: addVerbs.contains) || words.contains(where: newWords.contains)
        let pins = words.contains(where: pinVerbs.contains)
        let nounFirst = verb.map(isNoun) == true && lead + 1 < words.count && ["for", "fur", "to", "zu", "zum", "zur"].contains(words[lead + 1])
        if hasNoun, adds || nounFirst { return make(.add, pin: !pinPlaces.isEmpty) }
        if let verb, PromptRouter.changeVerbs.contains(verb) { return nil }
        let pinsFirst = verb.map(pinVerbs.contains) == true
        if places.isEmpty {
            return (pinsFirst || last.map(pinVerbs.contains) == true) && isKnown(name, in: known) ? make(.pin) : nil
        }
        if pinsFirst { return make(.pin) }
        guard !pinPlaces.isEmpty, !asksToBuild(words), !namesAnotherObject(words, places: places) else { return nil }
        let puts = pins || !laid.isEmpty || words.contains(where: putVerbs.contains) || (adds && pinPlaces.contains { earlierPlaces.contains(words[$0]) })
        return puts ? make(.pin) : nil
    }

    private static func isKnown(_ name: String, in known: [MiniAppRef]) -> Bool {
        if case .one = MiniAppResolver.resolve(name, in: known, minimumScore: 2) { return true }
        return ShortcutCatalog.entry(exactly: name) != nil
    }

    static func hasVerb(_ text: String) -> Bool {
        let verbs = PromptRouter.openVerbs.union(PromptRouter.deleteVerbs).union(PromptRouter.changeVerbs)
            .union(addVerbs).union(pinVerbs).union(unpinVerbs)
        return text.split { !$0.isLetter && !$0.isNumber }.map { fold(String($0)) }.contains(where: verbs.contains)
    }

    static func isNoun(_ word: String) -> Bool {
        nouns.contains(word) || (word.count > 8 && (word.hasSuffix("shortcut") || word.hasSuffix("verknupfung")))
    }

    /// The Library, or the dock and sidebar it replaced.
    static func isPinPlace(_ word: String) -> Bool {
        libraryWords.union(earlierPlaces).contains(word.lowercased())
    }

    /// "to my library" at the end of a clause, but not the subject of an app: "a music library widget".
    private static func isLibraryPlace(at index: Int, in words: [String]) -> Bool {
        guard libraryWords.contains(words[index]),
              let before = preposition(before: index, in: words), placePrepositions.contains(before) else { return false }
        guard index + 1 < words.count else { return true }
        let next = words[index + 1]
        return conjunctions.contains(next) || particles.contains(next) || PromptRouter.politeWords.contains(next)
            || ["too", "also", "auch"].contains(next) || pinVerbs.contains(next) || putVerbs.contains(next) || layWords.contains(next)
            || PromptRouter.deleteVerbs.contains(next)
    }

    private static func preposition(before index: Int, in words: [String]) -> String? {
        words[..<index].last { !libraryArticles.contains($0) }
    }

    /// "from my library", which a thing comes out of.
    private static func isSource(at index: Int, in words: [String]) -> Bool {
        preposition(before: index, in: words).map(fromWords.contains) ?? false
    }

    /// "an app", "add widget for …" or "create … app", unlike "add the Sleep app" and "add Sleep app to my library".
    private static func asksToBuild(_ words: [String]) -> Bool {
        guard let object = words.firstIndex(where: PromptRouter.isObject) else { return false }
        if words.contains(where: PromptRouter.buildVerbs.subtracting(putVerbs).contains) { return true }
        let before = words[..<object]
        if let article = before.last(where: { indefiniteWords.contains($0) || definiteWords.contains($0) }) {
            return !definiteWords.contains(article) && !(newWords.contains(article) && before.contains(where: definiteWords.contains))
        }
        let named = before.contains { !stopWords.contains($0) }
        let place = words[(object + 1)...].firstIndex { libraryWords.contains($0) || earlierPlaces.contains($0) } ?? words.endIndex
        return !named || words[(object + 1)..<place].contains { !placePrepositions.contains($0) && !libraryArticles.contains($0) }
    }

    /// "In the Books app, add books …", or "The Books app should add books …": what goes to the Library is not the app, unlike "Spotify, add it …" and "Add the Sleep app and the Books app …".
    private static func namesAnotherObject(_ words: [String], places: Set<Int>) -> Bool {
        func names(_ range: Range<Int>) -> Bool { range.contains { !stopWords.contains(words[$0]) && !places.contains($0) } }
        let verb = words.firstIndex(where: addVerbs.union(pinVerbs).contains)
        if let app = words.firstIndex(where: PromptRouter.isObject), app < verb ?? words.count, names(0..<app),
           names(app + 1..<(words[app...].firstIndex(where: conjunctions.contains) ?? words.count)) { return true }
        guard let verb else { return false }
        return names(0..<verb) && names(verb + 1..<words.count)
    }

    /// In "the calendar app Fantastical" the name comes last. "Habit Tracker Pro" is a name itself, so after such a word
    /// only a known one counts.
    static func nameWords(tokens: [String], words: [String], places: Set<Int>, known: [MiniAppRef] = []) -> String {
        var clause: [String] = []
        var object: (end: Int, isApp: Bool)?
        for (index, (token, word)) in zip(tokens, words).enumerated() {
            if conjunctions.contains(word) {
                if !clause.isEmpty { break }
                continue
            }
            if !stopWords.contains(word) && !isNoun(word) && !places.contains(index) {
                clause.append(token)
            }
            if PromptRouter.isObject(word), !clause.isEmpty { object = (clause.count, ["app", "apps"].contains(word)) }
        }
        let name = ShortcutPlanner.displayName(clause.joined(separator: " "))
        guard let object, object.end < clause.count, !isKnown(name, in: known) else { return name }
        let last = ShortcutPlanner.displayName(clause[object.end...].joined(separator: " "))
        return object.isApp || isKnown(last, in: known) ? last : name
    }

    static func extractLink(_ text: String) -> (link: String?, rest: String) {
        let pattern = #"(?i)\b[a-z][a-z0-9+.\-]*://\S*|\b(?:mailto|tel|sms):\S+|\b(?:[a-z0-9\-]+\.)+(?:com|de|org|net|io|app|dev|ai|co|me|at|ch)\b(?:/\S*)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else {
            return (nil, text)
        }
        var link = String(text[range])
        while let end = link.last, ".,;!?)".contains(end), !link.hasSuffix("://") {
            link.removeLast()
        }
        var rest = text
        rest.replaceSubrange(range, with: " ")
        return (link, rest)
    }

    static func fold(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .replacingOccurrences(of: "ß", with: "ss")
    }

    static let libraryWords: Set<String> = ["library", "bibliothek"]
    static let earlierPlaces: Set<String> = ["dock", "sidebar", "seitenleiste", "seitenleist", "leiste"]
    static let definiteWords: Set<String> = ["the", "my", "our", "die", "der", "das", "den", "dem", "mein", "meine", "meinen", "meiner",
        "unsere", "unserer"]
    static let libraryArticles: Set<String> = definiteWords.union(["orbit", "orbits", "s"])
    static let indefiniteWords: Set<String> = Set(["a", "an", "another", "ein", "eine", "einen"]).union(newWords)
    static let placePrepositions: Set<String> = ["to", "in", "into", "on", "onto", "from", "off", "an", "auf", "aus", "von", "zu", "zur"]
    static let putVerbs: Set<String> = ["add", "put", "fuge", "fug", "hinzufugen", "hinzu", "lege", "leg", "setze", "setz", "pack", "packe"]
    static let layWords: Set<String> = ["legen", "packen"]

    static let nouns: Set<String> = Set(["shortcut", "shortcuts", "link", "links", "applink"]).union(germanNouns)

    static let germanNouns: Set<String> = ["verknupfung", "verknupfungen", "kurzbefehl", "kurzbefehle", "verlinkung"]
    static let addVerbs: Set<String> = Set(["add", "create", "make", "put", "set"]).union(germanAddVerbs)
    static let germanAddVerbs: Set<String> = ["fuge", "fug", "hinzufugen", "hinzu", "erstelle", "erstell",
        "erstellen", "lege", "leg", "anlegen", "mach", "mache", "machen", "setze", "setz", "pack", "packe"]
    static let newWords: Set<String> = Set(["new"]).union(germanNewWords)
    static let germanNewWords: Set<String> = ["neue", "neuen", "neuer", "neues"]
    static let pinVerbs: Set<String> = Set(["pin"]).union(germanPinVerbs)
    static let germanPinVerbs: Set<String> = ["pinne", "pinn", "pinnen", "anpinnen", "anheften", "hefte",
        "heft", "fixiere"]
    static let unpinVerbs: Set<String> = Set(["unpin"]).union(germanUnpinVerbs)
    static let germanUnpinVerbs: Set<String> = ["abpinnen", "losheften", "abheften"]
    static let fromWords: Set<String> = Set(["from", "off"]).union(germanFromWords)
    static let germanFromWords: Set<String> = ["aus", "vom", "von"]
    static let conjunctions: Set<String> = Set(["and", "then"]).union(germanConjunctions)
    static let germanConjunctions: Set<String> = ["und", "dann"]
    static let platformWords: Set<String> = ["ios", "ipados", "iphone", "ipad", "apple"]
    static let particles: Set<String> = Set(["an"]).union(germanParticles)
    static let germanParticles: Set<String> = ["fest", "ab", "hinzu", "rein", "hinein", "dazu", "drauf", "drin",
        "ein", "mit"]
    static let stopWords: Set<String> = MiniAppResolver.fillers.union(PromptRouter.politeWords).union(addVerbs).union(newWords)
        .union(pinVerbs).union(unpinVerbs).union(fromWords).union(PromptRouter.deleteVerbs).union(PromptRouter.openVerbs)
        .union(conjunctions).union(platformWords).union(particles)
        .union(["as", "and", "it", "an", "in", "into", "on", "onto", "of", "homescreen", "my", "our", "also", "too", "i",
                "want", "will", "need", "hey", "orbit"])
        .union(germanStopWords)
    static let germanStopWords: Set<String> = [
        "als", "und", "ihn", "sie", "es", "ans", "ins", "im", "auf", "zum", "zur", "fur", "einer", "eines", "loschen",
        "entfernen", "offnen", "hinzufugen", "hinzu", "startbildschirm", "unsere", "unser", "deine", "dein", "noch", "gerne",
        "gern", "auch", "ich", "mochte", "brauche", "der", "die", "das", "dem", "den",
    ]
}

enum ShortcutReplies {
    static func added(_ shortcut: AppShortcut, pinned: Bool) -> String {
        var text = "Added “\(shortcut.name)” to your apps"
        if pinned {
            text += " and pinned it to the Library"
        }
        text += "."
        if case .shortcut(let name) = shortcut.target {
            text += " " + setup(shortcutName: name)
        }
        return text
    }

    static func setup(shortcutName name: String) -> String {
        "Orbit doesn’t know a link for this app, so it runs the Shortcuts-app shortcut “\(name)”. Once: in the Shortcuts app, create a shortcut named “\(name)” with the “Open App” action."
    }

    static func exists(_ shortcut: AppShortcut) -> String {
        "“\(shortcut.name)” is already in your apps."
    }

    static func updated(_ shortcut: AppShortcut) -> String {
        "Updated “\(shortcut.name)”."
    }

    static func confirmDelete(_ shortcut: AppShortcut) -> String {
        "Delete the shortcut “\(shortcut.name)”? The app itself stays installed."
    }

    static func pinned(_ name: String) -> String {
        "Pinned “\(name)” to the Library."
    }

    static func unpinned(_ name: String) -> String {
        "Unpinned “\(name)” from the Library."
    }

    static func notFound(_ name: String, shortcuts: [AppShortcut]) -> String {
        var text = "I couldn’t find a shortcut called “\(name)”."
        if !shortcuts.isEmpty {
            text += " Your shortcuts: \(shortcuts.map(\.name).joined(separator: ", "))."
        }
        return text
    }

    static func openFailed(_ shortcut: AppShortcut) -> String {
        switch shortcut.target {
        case .url(let link):
            "“\(shortcut.name)” didn’t open. The app may not be installed, or its link (\(link)) is wrong: long-press the shortcut in Apps to edit it."
        case .shortcut(let name):
            "Shortcuts couldn’t run “\(name)”. In the Shortcuts app, create a shortcut with that name and the “Open App” action."
        }
    }

    static func addedPill(_ shortcut: AppShortcut, pinned: Bool) -> String {
        guard pinned else { return "Shortcut “\(shortcut.name)” created" }
        return pinPill(shortcut.name, on: true)
    }

    static func updatedPill(_ shortcut: AppShortcut) -> String {
        "Updated “\(shortcut.name)”"
    }

    static func pinPill(_ name: String, on: Bool) -> String {
        on ? "“\(name)” added to the Library" : "“\(name)” removed from the Library"
    }

    static func openingPill(_ name: String) -> String {
        "Opening “\(name)”"
    }

    static func askFallback(_ shortcut: AppShortcut) -> String {
        let close = ShortcutCatalog.closest(to: shortcut.name)
        if !close.isEmpty {
            let quoted = close.map { "“\($0)”" }.joined(separator: " or ")
            return "Did you mean \(quoted)? Then tell me the name. Otherwise I’ll add a shortcut that runs the Shortcuts-app shortcut “\(shortcut.name)”."
        }
        return "I understood “\(shortcut.name)”, but none of the \(ShortcutCatalog.entries.count) apps Orbit knows a link for matches. Should I add a shortcut that runs the Shortcuts-app shortcut “\(shortcut.name)” instead? Or did you mean another app? Then tell me its name."
    }

    static func fallbackDeclined() -> String {
        "Okay, nothing added."
    }

    static func isYes(_ text: String) -> Bool {
        let words = text.split { !$0.isLetter }.map { ShortcutRouter.fold(String($0)) }
        let yes = Set(["yes", "ok", "okay", "yep", "sure"]).union(germanYes)
        let filler = Set(["please", "so", "do", "it", "that", "go", "ahead", "the", "fallback"]).union(germanYesFiller)
        return words.contains(where: yes.contains) && words.allSatisfy { yes.contains($0) || filler.contains($0) }
    }

    static let germanYes: Set<String> = ["ja", "klar", "jep", "jo", "genau", "passt", "gerne", "gern"]
    static let germanYesFiller: Set<String> = ["bitte", "mach", "machs", "mache", "das", "es", "gut", "einfach", "dann",
                                               "nimm", "den", "kurzbefehl"]

    static func badLink(_ link: String) -> String {
        "“\(link)” can’t open an app. A link looks like spotify:// or https://…"
    }
}
