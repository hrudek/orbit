import Foundation

/// A request about shortcuts, from the chat's `manage_shortcut` tool or from the prompt router. Nothing here acts:
/// `ShortcutPlanner` turns it into a plan, and the chat runs the plan (a delete only after the person confirms).
struct ShortcutCommand: Equatable, Sendable {
    enum Action: String, Sendable, CaseIterable {
        case add, edit, delete, open, pin, unpin
    }

    var action: Action
    /// The app or shortcut, as the person named it ("T3 Code", "Spotify").
    var name: String
    /// A link the person gave (`spotify://`, `https://…`).
    var url: String?
    /// A shortcut in the Shortcuts app that opens the app.
    var shortcutName: String?
    /// edit: the new display name.
    var newName: String?
    /// An SF Symbol name or one emoji.
    var icon: String?
    /// A color name (`blue`) or `#RRGGBB`.
    var color: String?
    /// add: also pin it there; pin and unpin: the place.
    var pin: PinPlace?

    init(action: Action, name: String, url: String? = nil, shortcutName: String? = nil, newName: String? = nil,
         icon: String? = nil, color: String? = nil, pin: PinPlace? = nil) {
        self.action = action
        self.name = name
        self.url = url
        self.shortcutName = shortcutName
        self.newName = newName
        self.icon = icon
        self.color = color
        self.pin = pin
    }

    /// The `manage_shortcut` tool's input; nil without an action or a name.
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
                  icon: text("icon"), color: text("color"), pin: text("pin").flatMap(PinPlace.init(rawValue:)))
    }

    static let tool = ChatTool(
        name: "manage_shortcut",
        description: "Adds, edits or deletes a shortcut on Orbit's Apps screen that opens another installed app, or pins one to the Dock or sidebar. Adding needs no confirmation; Orbit asks the person to confirm a delete.",
        parameters: ["type": "object", "properties": [
            "action": ["type": "string", "enum": ["add", "edit", "delete", "pin", "unpin"]],
            "name": ["type": "string", "description": "The app's name, e.g. T3 Code or Spotify; for edit and delete the shortcut's current name"],
            "url": ["type": "string", "description": "Only when the person gave a link or URL scheme (spotify://, https://…). Never invent one: Orbit fills in known apps itself."],
            "shortcut_name": ["type": "string", "description": "Only when the person names a shortcut in the Shortcuts app that opens the app; never for a known app"],
            "new_name": ["type": "string", "description": "edit: the new display name"],
            "icon": ["type": "string", "description": "Only when the person asks for a specific icon: an SF Symbol name or one emoji. Leave it out otherwise, so the app's real icon shows."],
            "color": ["type": "string", "description": "red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray or #RRGGBB"],
            "pin": ["type": "string", "enum": ["dock", "sidebar"], "description": "add: also pin it, only when the person asks; pin and unpin: where"],
        ], "required": ["action", "name"]])
}

/// What a shortcut command will do, decided from the stored shortcuts and mini-apps.
enum ShortcutPlan: Equatable, Sendable {
    /// A new shortcut, pinned there too when asked.
    case add(AppShortcut, pin: PinPlace?)
    /// The app already has a shortcut; pin it when asked.
    case exists(AppShortcut, pin: PinPlace?)
    case update(AppShortcut)
    /// Waits for the person's confirmation.
    case confirmDelete(AppShortcut)
    case open(AppShortcut)
    case pin(PinRef, name: String, PinPlace)
    case unpin(PinRef, name: String, PinPlace)
    case notFound(String)
    /// No known app has that name: the Shortcuts-app fallback, proposed. It waits for the person's yes.
    case unknownApp(AppShortcut, pin: PinPlace?)
    /// A link that cannot open anything.
    case badLink(String)
}

enum ShortcutPlanner {
    static func plan(_ command: ShortcutCommand, shortcuts: [AppShortcut], miniApps: [MiniAppRef]) -> ShortcutPlan {
        var command = command
        // The model echoing a known app's name as the Shortcuts-app shortcut: the app's own link opens it directly.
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
            let place = command.pin ?? .dock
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
                return command.action == .pin ? .pin(ref, name: name, place) : .unpin(ref, name: name, place)
            }
            guard command.action == .pin else { return .notFound(command.name) }
            // "Pin Spotify to the dock" without a Spotify shortcut yet: add one, pinned.
            var add = command
            add.action = .add
            add.pin = place
            return make(add, existing: shortcuts)
        }
    }

    /// The shortcut a name means: its name or id, or the catalog app it was made from ("die T3 Code-App").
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

    /// A new shortcut: the given link or Shortcuts-app shortcut, else the catalog's link. Else the Shortcuts-app
    /// fallback named after the app, only proposed: the name may be misread.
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

    /// The look the command asks for, where it is valid.
    private static func apply(_ command: ShortcutCommand, to shortcut: inout AppShortcut) {
        if let icon = AppShortcut.validIcon(command.icon) {
            shortcut.icon = icon
            shortcut.usesOwnIcon = true
        }
        if let color = command.color.flatMap({ try? MiniAppColor(string: $0.lowercased()) }) {
            shortcut.tint = color
        }
    }

    /// The name as typed, with a capital first letter when it is all lowercase ("spotify" is "Spotify").
    static func displayName(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard trimmed == trimmed.lowercased() else { return trimmed }
        return trimmed.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

/// Explicit shortcut requests in English and German, so they never reach the mini-app builder or a mini-app
/// delete: "füge einen Shortcut zu der T3 Code-App hinzu", "add a shortcut to Spotify", "pin Spotify to the dock",
/// "lösche den Shortcut X". Questions ("how do I add a shortcut?") are left to the chat.
enum ShortcutRouter {
    static func command(in text: String) -> ShortcutCommand? {
        let (link, rest) = extractLink(text)
        let tokens = rest.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let words = tokens.map(fold)
        guard !words.isEmpty || link != nil else { return nil }
        if let first = words.first, PromptRouter.questionStarts.contains(first) || ["how", "wie"].contains(first) { return nil }
        if words.contains(where: PromptRouter.negations.contains) { return nil }
        let hasNoun = words.contains(where: isNoun)
        let place = words.lazy.compactMap(placeWord).first
        let lead = words.prefix { PromptRouter.politeWords.contains($0) }.count
        let verb = lead < words.count ? words[lead] : nil
        let last = words.last
        let name = nameWords(tokens: tokens, words: words)

        func make(_ action: ShortcutCommand.Action, pin: PinPlace? = nil) -> ShortcutCommand? {
            guard !name.isEmpty || (action == .add && link != nil) else { return nil }
            return ShortcutCommand(action: action, name: name, url: action == .add ? link : nil, pin: pin)
        }

        // Unpin: "unpin Spotify", "remove Spotify from the dock", "entferne Spotify aus der Seitenleiste".
        if let verb, unpinVerbs.contains(verb) { return make(.unpin, pin: place ?? .dock) }
        if let place, let verb, PromptRouter.deleteVerbs.contains(verb), words.contains(where: fromWords.contains) {
            return make(.unpin, pin: place)
        }
        // Delete and open name the shortcut: "lösche den Shortcut X", "delete the Spotify shortcut", "Shortcut X löschen".
        if hasNoun {
            // "lösche das Icon vom Halide-Shortcut" is about its icon: the chat has the tools for it.
            if PromptRouter.namesIcon(words, shortcuts: []) { return nil }
            if let verb, PromptRouter.deleteVerbs.contains(verb) { return make(.delete) }
            if let last, ["loschen", "entfernen"].contains(last), words.count <= 7 { return make(.delete) }
            if let verb, PromptRouter.openVerbs.contains(verb) { return make(.open) }
        }
        let adds = words.contains(where: addVerbs.contains) || words.contains(where: newWords.contains)
        let pins = words.contains(where: pinVerbs.contains)
        // Add: "add a shortcut to Spotify", "füge einen Shortcut zu der T3 Code-App hinzu", "neue Verknüpfung für Notion",
        // also "… and pin it to the dock", and the noun first: "Shortcut für die Einstellungen-App".
        let nounFirst = verb.map(isNoun) == true && lead + 1 < words.count && ["for", "fur", "to", "zu", "zum", "zur"].contains(words[lead + 1])
        if hasNoun, adds || nounFirst { return make(.add, pin: place) }
        // Pin: "pin Spotify to the dock", "pinne Spotify ans Dock", "add Spotify to the sidebar".
        if let place, pins || adds { return make(.pin, pin: place) }
        return nil
    }

    /// The text asks for something ("Spotify öffnen", "pin Notion") rather than naming an app.
    static func hasVerb(_ text: String) -> Bool {
        let verbs = PromptRouter.openVerbs.union(PromptRouter.deleteVerbs).union(PromptRouter.changeVerbs)
            .union(addVerbs).union(pinVerbs).union(unpinVerbs)
        return text.split { !$0.isLetter && !$0.isNumber }.map { fold(String($0)) }.contains(where: verbs.contains)
    }

    static func isNoun(_ word: String) -> Bool {
        nouns.contains(word) || (word.count > 8 && (word.hasSuffix("shortcut") || word.hasSuffix("verknupfung")))
    }

    static func placeWord(_ word: String) -> PinPlace? {
        if word == "dock" { return .dock }
        if ["sidebar", "seitenleiste", "seitenleist", "leiste"].contains(word) { return .sidebar }
        return nil
    }

    /// The tokens that name the app, as typed: everything but verbs, articles, prepositions, the nouns, platform
    /// words ("iOS") and verb particles ("pinne es fest"). Only the first clause that names something counts:
    /// "… zu der Files-App und pinne es im Dock fest" names Files, never "Files fest".
    static func nameWords(tokens: [String], words: [String]) -> String {
        var clause: [String] = []
        for (token, word) in zip(tokens, words) {
            if conjunctions.contains(word) {
                if !clause.isEmpty { break }
                continue
            }
            if !stopWords.contains(word) && !isNoun(word) && placeWord(word) == nil {
                clause.append(token)
            }
        }
        return ShortcutPlanner.displayName(clause.joined(separator: " "))
    }

    /// A link in the text (`spotify://`, `mailto:…`, `https://…`, `example.com`) and the text without it.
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

    static let nouns: Set<String> = ["shortcut", "shortcuts", "verknupfung", "verknupfungen", "kurzbefehl", "kurzbefehle",
                                     "link", "links", "verlinkung", "applink"]
    static let addVerbs: Set<String> = ["add", "create", "make", "put", "set", "fuge", "fug", "hinzufugen", "hinzu", "erstelle",
                                        "erstell", "erstellen", "lege", "leg", "anlegen", "mach", "mache", "machen", "setze",
                                        "setz", "pack", "packe"]
    static let newWords: Set<String> = ["new", "neue", "neuen", "neuer", "neues"]
    static let pinVerbs: Set<String> = ["pin", "pinne", "pinn", "pinnen", "anpinnen", "anheften", "hefte", "heft", "fixiere"]
    static let unpinVerbs: Set<String> = ["unpin", "abpinnen", "losheften", "abheften"]
    static let fromWords: Set<String> = ["from", "aus", "vom", "von", "off"]
    static let conjunctions: Set<String> = ["and", "und", "then", "dann"]
    /// "iOS-Files-App" is Files.
    static let platformWords: Set<String> = ["ios", "ipados", "iphone", "ipad", "apple"]
    /// The rest of a German separable verb: "pinne es fest", "leg sie ab", "pack sie rein".
    static let particles: Set<String> = ["fest", "an", "ab", "hinzu", "rein", "hinein", "dazu", "drauf", "drin", "ein", "mit"]
    static let stopWords: Set<String> = MiniAppResolver.fillers.union(PromptRouter.politeWords).union(addVerbs).union(newWords)
        .union(pinVerbs).union(unpinVerbs).union(fromWords).union(PromptRouter.deleteVerbs).union(PromptRouter.openVerbs)
        .union(conjunctions).union(platformWords).union(particles)
        .union(["als", "as", "and", "und", "it", "ihn", "sie", "es", "ans", "an", "ins", "in", "im", "into", "on", "onto", "auf",
                "zum", "zur", "fur", "of", "einer", "eines", "loschen", "entfernen", "offnen", "hinzufugen", "hinzu",
                "homescreen", "startbildschirm", "my", "our", "unsere", "unser", "deine", "dein", "noch", "gerne",
                "gern", "also", "auch", "too", "i", "ich", "want", "will", "mochte", "brauche", "need", "hey", "orbit",
                "der", "die", "das", "dem", "den"])
}

/// What the chat says about shortcuts, in the language of the request.
enum ShortcutReplies {
    static func isGerman(_ text: String) -> Bool {
        if DemoChat.isGerman(text) { return true }
        let words = Set(PromptWords(text).all)
        return !words.isDisjoint(with: ["fuge", "hinzu", "hinzufugen", "verknupfung", "pinne", "ans", "seitenleiste", "zur",
                                        "zum", "fur", "einen", "eine", "erstelle", "kurzbefehl", "entferne", "offne"])
    }

    static func added(_ shortcut: AppShortcut, pinned place: PinPlace?, german: Bool) -> String {
        var text = german ? "„\(shortcut.name)“ ist jetzt in deinen Apps" : "Added “\(shortcut.name)” to your apps"
        if let place {
            text += german ? " und \(place == .dock ? "im Dock" : "in der Seitenleiste") angeheftet" : " and pinned it to the \(place.title)"
        }
        text += "."
        if case .shortcut(let name) = shortcut.target {
            text += " " + setup(shortcutName: name, german: german)
        }
        return text
    }

    /// The one-time step for the Shortcuts-app fallback.
    static func setup(shortcutName name: String, german: Bool) -> String {
        german
            ? "Orbit kennt keinen Link für diese App, deshalb startet die Verknüpfung den Kurzbefehl „\(name)“. Einmalig: Leg in der Kurzbefehle-App einen Kurzbefehl „\(name)“ mit der Aktion „App öffnen“ an."
            : "Orbit doesn’t know a link for this app, so it runs the Shortcuts-app shortcut “\(name)”. Once: in the Shortcuts app, create a shortcut named “\(name)” with the “Open App” action."
    }

    static func exists(_ shortcut: AppShortcut, german: Bool) -> String {
        german ? "„\(shortcut.name)“ ist schon in deinen Apps." : "“\(shortcut.name)” is already in your apps."
    }

    static func updated(_ shortcut: AppShortcut, german: Bool) -> String {
        german ? "„\(shortcut.name)“ geändert." : "Updated “\(shortcut.name)”."
    }

    static func confirmDelete(_ shortcut: AppShortcut, german: Bool) -> String {
        german ? "Die Verknüpfung „\(shortcut.name)“ löschen? Die App selbst bleibt installiert."
            : "Delete the shortcut “\(shortcut.name)”? The app itself stays installed."
    }

    static func pinned(_ name: String, to place: PinPlace, german: Bool) -> String {
        german ? "„\(name)“ ist jetzt \(place == .dock ? "im Dock" : "in der Seitenleiste") angeheftet."
            : "Pinned “\(name)” to the \(place.title)."
    }

    static func unpinned(_ name: String, from place: PinPlace, german: Bool) -> String {
        german ? "„\(name)“ ist nicht mehr \(place == .dock ? "im Dock" : "in der Seitenleiste")."
            : "Unpinned “\(name)” from the \(place.title)."
    }

    static func notFound(_ name: String, shortcuts: [AppShortcut], german: Bool) -> String {
        var text = german ? "Ich finde keine Verknüpfung „\(name)“." : "I couldn’t find a shortcut called “\(name)”."
        if !shortcuts.isEmpty {
            let names = shortcuts.map(\.name).joined(separator: ", ")
            text += german ? " Deine Verknüpfungen: \(names)." : " Your shortcuts: \(names)."
        }
        return text
    }

    /// When `openURL` refused: the app is missing or the link is wrong; a Shortcuts-app shortcut needs its setup.
    static func openFailed(_ shortcut: AppShortcut) -> String {
        switch shortcut.target {
        case .url(let link):
            "“\(shortcut.name)” didn’t open. The app may not be installed, or its link (\(link)) is wrong: long-press the shortcut in Apps to edit it."
        case .shortcut(let name):
            "Shortcuts couldn’t run “\(name)”. In the Shortcuts app, create a shortcut with that name and the “Open App” action."
        }
    }

    // MARK: Success pills: one short line in place of the chat.

    static func addedPill(_ shortcut: AppShortcut, pinned place: PinPlace?, german: Bool) -> String {
        guard let place else { return german ? "Verknüpfung „\(shortcut.name)“ erstellt" : "Shortcut “\(shortcut.name)” created" }
        return pinPill(shortcut.name, place, on: true, german: german)
    }

    static func updatedPill(_ shortcut: AppShortcut, german: Bool) -> String {
        german ? "„\(shortcut.name)“ geändert" : "Updated “\(shortcut.name)”"
    }

    static func pinPill(_ name: String, _ place: PinPlace, on: Bool, german: Bool) -> String {
        let spot = german ? (place == .dock ? "im Dock" : "in der Seitenleiste") : "the \(place.title)"
        if on { return german ? "„\(name)“ ist \(spot)" : "“\(name)” added to \(spot)" }
        return german ? "„\(name)“ nicht mehr \(spot)" : "“\(name)” removed from \(spot)"
    }

    static func openingPill(_ name: String, german: Bool) -> String {
        german ? "Öffne „\(name)“" : "Opening “\(name)”"
    }

    /// The fallback, asked first: what was understood, where Orbit looked, and what it would do instead.
    /// The closest catalog names come first: "Meintest du „Dateien“?"
    static func askFallback(_ shortcut: AppShortcut, german: Bool) -> String {
        let close = ShortcutCatalog.closest(to: shortcut.name)
        let quoted = close.map { german ? "„\($0)“" : "“\($0)”" }.joined(separator: german ? " oder " : " or ")
        if !close.isEmpty {
            return german
                ? "Meintest du \(quoted)? Dann schreib mir den Namen. Sonst lege ich eine Verknüpfung an, die den Kurzbefehl „\(shortcut.name)“ aus der Kurzbefehle-App startet."
                : "Did you mean \(quoted)? Then tell me the name. Otherwise I’ll add a shortcut that runs the Shortcuts-app shortcut “\(shortcut.name)”."
        }
        return german
            ? "Ich habe „\(shortcut.name)“ verstanden, aber unter den \(ShortcutCatalog.entries.count) Apps, für die Orbit einen Link kennt, keine passende gefunden. Soll ich stattdessen eine Verknüpfung anlegen, die den Kurzbefehl „\(shortcut.name)“ aus der Kurzbefehle-App startet? Oder meintest du eine andere App? Dann schreib mir ihren Namen."
            : "I understood “\(shortcut.name)”, but none of the \(ShortcutCatalog.entries.count) apps Orbit knows a link for matches. Should I add a shortcut that runs the Shortcuts-app shortcut “\(shortcut.name)” instead? Or did you mean another app? Then tell me its name."
    }

    static func fallbackDeclined(german: Bool) -> String {
        german ? "Okay, ich lege nichts an." : "Okay, nothing added."
    }

    /// "ja", "ja, mach so", "yes please", "ok": a yes to an open proposal, nothing more.
    static func isYes(_ text: String) -> Bool {
        let words = text.split { !$0.isLetter }.map { ShortcutRouter.fold(String($0)) }
        let yes: Set<String> = ["ja", "yes", "ok", "okay", "klar", "jep", "jo", "yep", "sure", "genau", "passt", "gerne", "gern"]
        let filler: Set<String> = ["bitte", "please", "mach", "machs", "mache", "so", "das", "es", "do", "it", "that", "go",
                                   "ahead", "gut", "einfach", "dann", "the", "fallback", "nimm", "den", "kurzbefehl"]
        return words.contains(where: yes.contains) && words.allSatisfy { yes.contains($0) || filler.contains($0) }
    }

    static func badLink(_ link: String, german: Bool) -> String {
        german ? "Mit „\(link)“ kann ich keine App öffnen. Ein Link sieht so aus: spotify:// oder https://…"
            : "“\(link)” can’t open an app. A link looks like spotify:// or https://…"
    }
}
