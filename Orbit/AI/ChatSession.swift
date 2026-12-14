import Foundation
import Observation

/// What the chat hands to the app: building, opening and deleting happen outside it.
struct ChatActions {
    /// Opens the mini-app builder: a new mini-app (nil) or a change to this one, with the instruction.
    var build: @MainActor (MiniAppRef?, String) -> Void = { _, _ in }
    var open: @MainActor (MiniAppRef) -> Void = { _ in }
    /// The mini-app menu's delete: store, sync tombstone and Executor. Runs only after the person confirmed.
    var delete: @MainActor (MiniAppRef) async throws -> Void = { _ in }
    /// Brings back an app deleted on this phone, as it was.
    var restore: @MainActor (MiniAppRef) async throws -> Void = { _ in }
    /// Writes an event name to the logs; never values, keys or text.
    var log: @MainActor (String) -> Void = { _ in }
    /// Saves a new or changed shortcut, pinning it there when asked.
    var saveShortcut: @MainActor (AppShortcut, PinPlace?) throws -> Void = { _, _ in }
    /// Deletes a shortcut and its pins. Runs only after the person confirmed.
    var deleteShortcut: @MainActor (AppShortcut) throws -> Void = { _ in }
    var openShortcut: @MainActor (AppShortcut) -> Void = { _ in }
    /// Pins (true) or unpins a mini-app or shortcut.
    var setPin: @MainActor (PinRef, PinPlace, Bool) throws -> Void = { _, _, _ in }
    /// Searches the App Store for what the person asked; only after they asked.
    var searchAppIcons: @MainActor (String) async throws -> [AppStoreIcon.App] = { _ in [] }
}

/// The conversation of one prompt sheet, kept in memory: questions, answers with their sources, and cards
/// that wait for a tap (confirm a delete, pick one of several mini-apps).
@MainActor
@Observable
final class ChatSession: Identifiable {
    struct Message: Identifiable, Equatable {
        enum Role: Equatable { case user, assistant }

        let id = UUID()
        var role: Role
        var text: String
        /// The keys the answer read, for "used: …" and "Make this a mini-app".
        var readings: [DataReading] = []
        var failed = false
        var card: Card?
        /// The question this answer belongs to.
        var question: String?
        /// A command that finished at once with nothing more to read: the short line of the success pill.
        var instant: String?

        /// "used: Steps today, Step goal".
        var sources: [String] {
            readings.filter { $0.status == .ok }.map(\.label)
        }

        /// Sources Orbit may not read; the answer shows a button to Data Access.
        var missingAccess: [Permission] {
            var seen = Set<Permission>()
            return readings.filter { $0.status == .noAccess }.compactMap(\.permission).filter { seen.insert($0).inserted }
        }

        /// A real answer to a question can become a mini-app.
        var canBecomeMiniApp: Bool {
            role == .assistant && !failed && card == nil && question != nil
        }
    }

    enum Card: Equatable {
        /// "Delete Sleep?" with Delete and Cancel.
        case confirmDelete(MiniAppRef)
        /// "Delete the shortcut Spotify?" with Delete and Cancel.
        case confirmDeleteShortcut(AppShortcut)
        /// Several mini-apps fit the name.
        case choose(MiniAppAction, [MiniAppRef])
        /// An Executor write ("Send Max an e-mail …") with Confirm and Cancel; it runs only after Confirm.
        case confirmExecutor(ChatConfirmation)
        /// App Store results A, B, … for a shortcut's icon; only the person's tap or letter chooses.
        case chooseAppIcon(AppShortcut, [AppStoreIcon.App])
        /// No known app has the name: add the Shortcuts-app fallback? A yes, typed or tapped, adds it; another
        /// app's name adds that one instead.
        case confirmFallback(AppShortcut, PinPlace?)
        /// A new app named like one deleted on this phone: restore that one, or build the new one with this
        /// instruction.
        case offerRestore(MiniAppRef, String)
    }

    enum Phase: Equatable {
        case idle
        case working(ChatProgress)
    }

    let id = UUID()
    var input = ""
    private(set) var messages: [Message] = []
    private(set) var phase = Phase.idle

    @ObservationIgnored var actions = ChatActions()
    @ObservationIgnored private let makeEngine: @MainActor () throws -> any ChatEngine
    @ObservationIgnored private let apps: @MainActor () -> [MiniAppRef]
    @ObservationIgnored private let shortcuts: @MainActor () -> [AppShortcut]
    /// Apps deleted on this phone that can be restored.
    @ObservationIgnored private let deleted: @MainActor () -> [MiniAppRef]
    /// Whether mini-apps also live in Executor, for the delete confirmation.
    @ObservationIgnored private let synced: @MainActor () -> Bool
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var run: UUID?
    /// Executor writes waiting for Confirm or Cancel, by the id of their card's message.
    @ObservationIgnored private var confirmations: [UUID: CheckedContinuation<Bool, Never>] = [:]
    /// The engine with the provider's fast model for the first prompt. Set: every prompt goes to a model that calls
    /// tools, and the rule router only steps in without one or offline.
    @ObservationIgnored private let makeFastEngine: (@MainActor () throws -> any ChatEngine)?
    /// The first prompt is with the fast model; the home screen shows "Working …" meanwhile.
    private(set) var routing = false
    /// A build or change went to the builder: the chat has nothing more to show for it.
    private(set) var handedOff = false

    init(apps: @escaping @MainActor () -> [MiniAppRef], shortcuts: @escaping @MainActor () -> [AppShortcut] = { [] },
         deleted: @escaping @MainActor () -> [MiniAppRef] = { [] },
         synced: @escaping @MainActor () -> Bool = { false },
         makeFastEngine: (@MainActor () throws -> any ChatEngine)? = nil,
         makeEngine: @escaping @MainActor () throws -> any ChatEngine) {
        self.apps = apps
        self.shortcuts = shortcuts
        self.deleted = deleted
        self.synced = synced
        self.makeFastEngine = makeFastEngine
        self.makeEngine = makeEngine
    }

    var isWorking: Bool { phase != .idle }

    /// After the first prompt ran: the success pill to show instead of the chat, or nil to open the chat. Only one
    /// question with one finished answer that has nothing to read, confirm or choose.
    var silentSuccess: String? {
        guard !isWorking, messages.count == 2, messages[0].role == .user, messages[1].role == .assistant,
              !messages[1].failed, messages[1].card == nil else { return nil }
        return messages[1].instant
    }

    /// The first prompt only asked to delete an app or a shortcut: its confirmation, which home shows as a small
    /// dialog instead of the chat.
    var deleteConfirmation: Message? {
        guard messages.count == 2, messages[0].role == .user, let card = messages[1].card else { return nil }
        switch card {
        case .confirmDelete, .confirmDeleteShortcut: return messages[1]
        default: return nil
        }
    }

    var canSend: Bool {
        !isWorking && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Sends the input field.
    func sendInput() {
        guard canSend else { return }
        let text = input
        input = ""
        send(text)
    }

    /// Routes a prompt: to a model that calls tools when there is one (the fast model first), else explicit build,
    /// change, delete and open requests by rule and everything else to the model.
    @discardableResult
    func send(_ prompt: String) -> Task<Void, Never>? {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWorking else { return nil }
        messages.append(Message(role: .user, text: text))
        if let (message, app) = typedIconChoice(text) {
            chooseAppIcon(app, in: message)
            return nil
        }
        if let message = openFallback {
            if ShortcutReplies.isYes(text) {
                confirmFallback(in: message)
                return nil
            }
            // The app's right name: "ChatGPT" after "I understood “Chat G”".
            if case .confirmFallback(_, let place) = message.card, text.split(separator: " ").count <= 4,
               !ShortcutRouter.hasVerb(text), let entry = ShortcutCatalog.entry(named: text), resolve(message) {
                manageShortcut(ShortcutCommand(action: .add, name: entry.name, pin: place), question: message.question ?? text)
                return nil
            }
        }
        if let engine = toolEngine() {
            routing = messages.count == 1
            return ask(text, engine: engine, rulesWhenOffline: true, fallback: routing ? makeEngine : nil)
        }
        return routeByRules(text)
    }

    /// With the fast engine set: the fast engine for the first prompt, the main one after it; nil when neither
    /// calls tools (no provider, Apple Intelligence).
    private func toolEngine() -> (any ChatEngine)? {
        guard let makeFastEngine else { return nil }
        let engine = messages.count == 1 ? try? makeFastEngine() : try? makeEngine()
        return engine?.callsTools == true ? engine : nil
    }

    /// The offline path: explicit requests by rule, the rest to the model.
    private func routeByRules(_ text: String) -> Task<Void, Never>? {
        switch PromptRouter.intent(of: text, apps: apps(), shortcuts: shortcutRefs, deleted: deleted()) {
        case .build:
            handOff(nil, text)
            return nil
        case .change(let app):
            handOff(app, text)
            return nil
        case .manage(let action, let target):
            manage(action, target)
            return nil
        case .reply(let notice):
            messages.append(Message(role: .assistant, text: notice.text(german: DemoChat.isGerman(text))))
            return nil
        case .shortcut(let command):
            manageShortcut(command, question: text)
            return nil
        case .answer:
            return ask(text)
        }
    }

    /// Asks the model; its answer, or its decision to build or manage, arrives later. `rulesWhenOffline`: without
    /// a connection the rule router handles the prompt instead.
    /// `fallback`: the main engine, asked once when the fast one rejects the request (a fast model id the provider
    /// doesn't know).
    private func ask(_ question: String, engine given: (any ChatEngine)? = nil, rulesWhenOffline: Bool = false,
                     fallback: (@MainActor () throws -> any ChatEngine)? = nil) -> Task<Void, Never>? {
        let engine: any ChatEngine
        do {
            engine = try given ?? makeEngine()
        } catch {
            fail(MiniAppComposer.message(for: error))
            return nil
        }
        actions.log("Chat: question sent")
        let run = UUID()
        let context = ChatContext(history: history, apps: apps(), shortcuts: shortcuts().map(\.name), confirm: { [weak self] confirmation in
            await self?.askToConfirm(confirmation, run: run) ?? false
        })
        self.run = run
        phase = .working(.thinking)
        let progress: @Sendable (ChatProgress) -> Void = { [weak self] step in
            Task { @MainActor in
                guard let self, self.run == run else { return }
                self.phase = .working(step)
            }
        }
        let task = Task { [weak self] in
            do {
                let outcome: ChatOutcome
                do {
                    outcome = try await engine.respond(to: question, context: context, progress: progress)
                } catch AIError.badRequest where fallback != nil {
                    self?.actions.log("Chat: fast model rejected, asking the main model")
                    outcome = try await fallback!().respond(to: question, context: context, progress: progress)
                }
                await self?.finish(outcome, question: question, run: run)
            } catch is CancellationError {
            } catch {
                guard let self, self.run == run else { return }
                self.done()
                if rulesWhenOffline, case .network? = error as? AIError {
                    self.actions.log("Chat: offline, routed by rule")
                    _ = self.routeByRules(question)
                    return
                }
                self.actions.log("Chat: answer failed")
                self.fail(MiniAppComposer.message(for: error))
            }
        }
        self.task = task
        return task
    }

    func cancel() {
        task?.cancel()
        declinePendingConfirmations()
        done()
    }

    /// Shows an Executor write as a card and waits for Confirm or Cancel. A stale run is declined at once.
    func askToConfirm(_ confirmation: ChatConfirmation, run: UUID) async -> Bool {
        guard run == self.run else { return false }
        let message = Message(role: .assistant, text: confirmation.text, card: .confirmExecutor(confirmation))
        messages.append(message)
        actions.log("Chat: Executor write proposed")
        return await withCheckedContinuation { confirmations[message.id] = $0 }
    }

    /// Confirm was tapped: the only way the chat writes through Executor.
    func confirmExecutor(in message: Message) {
        guard case .confirmExecutor = message.card, resolve(message) else { return }
        actions.log("Chat: Executor write confirmed")
        confirmations.removeValue(forKey: message.id)?.resume(returning: true)
    }

    private func declinePendingConfirmations() {
        for index in messages.indices where messages[index].card.map({ if case .confirmExecutor = $0 { true } else { false } }) == true {
            messages[index].card = nil
        }
        let pending = confirmations
        confirmations = [:]
        pending.values.forEach { $0.resume(returning: false) }
    }

    private func done() {
        task = nil
        run = nil
        phase = .idle
        routing = false
    }

    private func finish(_ outcome: ChatOutcome, question: String, run: UUID) async {
        guard run == self.run else { return }
        if case .findAppIcon(let name, let query) = outcome {
            return await findAppIcon(name, query: query, question: question, run: run)
        }
        done()
        switch outcome {
        case .answer(let text, let readings):
            actions.log("Chat: answered")
            let answer = text.isEmpty ? "I couldn’t find an answer to that." : text
            messages.append(Message(role: .assistant, text: answer, readings: readings, question: question))
        case .build(let instruction, let name):
            let target = name.map { MiniAppResolver.resolve($0, in: apps(), minimumScore: 2) }
            if case .one(let app)? = target {
                handOff(app, instruction)
            } else {
                handOff(nil, instruction)
            }
        case .manage(let action, let name):
            // The model's proposal gets the same checks as a typed command.
            if action == .delete, let notice = PromptRouter.deleteNotice(PromptWords(name).all) {
                messages.append(Message(role: .assistant, text: notice.text(german: DemoChat.isGerman(question))))
                return
            }
            let minimum = action == .delete && !PromptRouter.namesApp(PromptWords(name).all) ? 2 : 1
            manage(action, MiniAppResolver.resolve(name, in: action == .restore ? deleted() : apps(), minimumScore: minimum))
        case .shortcut(let command):
            manageShortcut(command, question: question)
        case .findAppIcon:
            break
        case .setAppIcon(let name, let choice):
            setAppIcon(name, choice: choice, question: question)
        }
    }

    private func fail(_ message: String) {
        messages.append(Message(role: .assistant, text: message, failed: true))
    }

    /// The finished exchanges, for follow-ups.
    var history: [ChatExchange] {
        messages.compactMap { message in
            guard message.role == .assistant, !message.failed, let question = message.question else { return nil }
            return ChatExchange(question: question, answer: message.text)
        }
    }

    // MARK: Building

    private func handOff(_ app: MiniAppRef?, _ instruction: String) {
        if app == nil, let deleted = deletedApp(namedIn: instruction) {
            actions.log("Chat: restore offered")
            messages.append(Message(role: .assistant,
                                    text: "You deleted “\(deleted.name)” earlier. Restore it as it was, or build a new one?",
                                    card: .offerRestore(deleted, instruction)))
            return
        }
        build(app, instruction)
    }

    /// The deleted app whose full name the instruction contains ("baue mir wieder eine Schritte-App").
    func deletedApp(namedIn instruction: String) -> MiniAppRef? {
        let words = PromptWords(instruction)
        return deleted().first { app in
            let name = PromptWords(app.name).all
            return !name.isEmpty && words.phraseIndex(name.joined(separator: " ")) != nil
        }
    }

    /// "Restore" on the offer: the deleted app comes back.
    func restoreOffered(in message: Message) {
        guard case .offerRestore(let app, _) = message.card, resolve(message) else { return }
        restore(app)
    }

    /// "Build new" on the offer: the builder starts with the instruction after all.
    func buildOffered(in message: Message) {
        guard case .offerRestore(_, let instruction) = message.card, resolve(message) else { return }
        build(nil, instruction)
    }

    private func build(_ app: MiniAppRef?, _ instruction: String) {
        actions.log(app == nil ? "Chat: build requested" : "Chat: change requested")
        handedOff = true
        messages.append(Message(role: .assistant, text: app.map { "Opening the builder for “\($0.name)” …" }
                                ?? "Opening the app builder …"))
        actions.build(app, instruction)
    }

    /// "Make this a mini-app": the question and the keys its answer read become the build instruction.
    func makeMiniApp(from message: Message) {
        guard let question = message.question else { return }
        handOff(nil, Self.buildInstruction(question: question, readings: message.readings))
    }

    static func buildInstruction(question: String, readings: [DataReading]) -> String {
        let keys = readings.filter { $0.status != .unknownKey }.map(\.key)
        var text = "Build an app that answers: \(question)"
        if !keys.isEmpty { text += "\nUse these data keys: \(keys.joined(separator: ", "))." }
        return text
    }

    // MARK: Managing mini-apps

    private func manage(_ action: MiniAppAction, _ target: MiniAppTarget) {
        actions.log(action == .delete ? "Chat: delete proposed" : action == .restore ? "Chat: restore requested" : "Chat: open requested")
        switch target {
        case .one(let app):
            perform(action, app)
        case .several(let apps):
            messages.append(Message(role: .assistant, text: "Several apps match. Which one?", card: .choose(action, apps)))
        case .none(let name) where action == .restore:
            let names = deleted().map(\.name)
            var text = "I couldn’t find a deleted app called “\(name)”."
            text += names.isEmpty ? " There are no deleted apps to restore." : " Deleted apps: \(names.joined(separator: ", "))."
            messages.append(Message(role: .assistant, text: text))
        case .none(let name):
            let names = apps().map(\.name)
            var text = "I couldn’t find an app called “\(name)”."
            if !names.isEmpty { text += " Your apps: \(names.joined(separator: ", "))." }
            messages.append(Message(role: .assistant, text: text))
        }
    }

    private func perform(_ action: MiniAppAction, _ app: MiniAppRef) {
        switch action {
        case .open:
            messages.append(Message(role: .assistant, text: "Opening “\(app.name)” …", instant: "Opening “\(app.name)”"))
            actions.open(app)
        case .delete:
            messages.append(Message(role: .assistant, text: confirmation(for: app), card: .confirmDelete(app)))
        case .restore:
            restore(app)
        }
    }

    /// Restoring needs no confirmation: it only brings back what the person deleted.
    private func restore(_ app: MiniAppRef) {
        let message = Message(role: .assistant, text: "Restoring “\(app.name)” …", instant: "Restoring “\(app.name)”")
        messages.append(message)
        Task { [weak self] in
            guard let self else { return }
            do {
                try await actions.restore(app)
                if let index = messages.firstIndex(where: { $0.id == message.id }) {
                    messages[index].text = "“\(app.name)” is back."
                }
            } catch {
                fail("“\(app.name)” could not be restored: \(error.localizedDescription)")
            }
        }
    }

    func confirmation(for app: MiniAppRef) -> String {
        "Delete “\(app.name)”? This removes it from this iPhone" + (synced() ? " and Executor." : ".")
            + " Widgets that show it become empty. You can restore it under Settings › Recently deleted."
    }

    /// A tap on one of several mini-apps.
    func choose(_ app: MiniAppRef, in message: Message) {
        guard case .choose(let action, _) = message.card, resolve(message) else { return }
        perform(action, app)
    }

    /// Delete was tapped: the only way the chat deletes anything.
    @discardableResult
    func confirmDelete(in message: Message) -> Task<Void, Never>? {
        if case .confirmDeleteShortcut(let shortcut) = message.card {
            confirmDeleteShortcut(shortcut, in: message)
            return nil
        }
        guard case .confirmDelete(let app) = message.card, apps().contains(app), resolve(message) else { return nil }
        actions.log("Chat: delete confirmed")
        return Task { [weak self] in
            guard let self else { return }
            do {
                try await actions.delete(app)
                messages.append(Message(role: .assistant, text: "“\(app.name)” deleted."))
            } catch {
                fail("“\(app.name)” could not be deleted: \(error.localizedDescription)")
            }
        }
    }

    func cancelCard(in message: Message) {
        guard let card = message.card, resolve(message) else { return }
        if case .confirmDelete(let app) = card {
            messages.append(Message(role: .assistant, text: "Okay, “\(app.name)” stays."))
        }
        if case .confirmExecutor = card {
            actions.log("Chat: Executor write declined")
            confirmations.removeValue(forKey: message.id)?.resume(returning: false)
        }
        if case .confirmDeleteShortcut(let shortcut) = card {
            messages.append(Message(role: .assistant, text: "Okay, “\(shortcut.name)” stays."))
        }
        if case .confirmFallback = card {
            messages.append(Message(role: .assistant,
                                    text: ShortcutReplies.fallbackDeclined(german: ShortcutReplies.isGerman(message.question ?? ""))))
        }
    }

    // MARK: App Store icons

    /// Searches the App Store as part of the run, so Stop cancels it, and shows the results to choose from, even a
    /// single one. A stopped or replaced run shows nothing.
    private func findAppIcon(_ name: String, query: String, question: String, run: UUID) async {
        let german = ShortcutReplies.isGerman(question)
        guard let shortcut = ShortcutPlanner.find(name, in: shortcuts()) else {
            done()
            let text = ShortcutReplies.notFound(name, shortcuts: shortcuts(), german: german)
            return messages.append(Message(role: .assistant, text: text))
        }
        actions.log("Chat: app icon search")
        var found: [AppStoreIcon.App] = []
        var failure: (any Error)?
        do {
            found = try await actions.searchAppIcons(query)
        } catch {
            failure = error
        }
        guard run == self.run else { return }
        done()
        if let failure { return fail(failure.localizedDescription) }
        let apps = Array(found.prefix(AppStoreIcon.searchLimit))
        guard !apps.isEmpty else {
            return messages.append(Message(role: .assistant, text: ShortcutReplies.noIconResults(query, german: german)))
        }
        messages.append(Message(role: .assistant, text: ShortcutReplies.chooseIcon(shortcut, apps, german: german),
                                card: .chooseAppIcon(shortcut, apps), question: question))
    }

    /// The model passes on the person's pick: a letter from the open results, or `none`.
    private func setAppIcon(_ name: String, choice: String, question: String) {
        let german = ShortcutReplies.isGerman(question)
        guard var shortcut = ShortcutPlanner.find(name, in: shortcuts()) else {
            let text = ShortcutReplies.notFound(name, shortcuts: shortcuts(), german: german)
            return messages.append(Message(role: .assistant, text: text))
        }
        if ["none", "no", "kein", "keins", "keines"].contains(choice.lowercased()) {
            shortcut.dropAppIcon()
            return save(shortcut, app: nil, german: german)
        }
        let open = messages.last { message in
            guard case .chooseAppIcon(let offered, _) = message.card else { return false }
            return offered.id == shortcut.id
        }
        guard let open, case .chooseAppIcon(_, let apps) = open.card,
              let index = AppStoreIcon.index(ofLetter: choice, count: apps.count) else {
            return messages.append(Message(role: .assistant, text: ShortcutReplies.noIconChoice(shortcut, german: german)))
        }
        chooseAppIcon(apps[index], in: open)
    }

    /// A tap on one of the results, or its letter typed as the reply.
    func chooseAppIcon(_ app: AppStoreIcon.App, in message: Message) {
        guard case .chooseAppIcon(let offered, let apps) = message.card, apps.contains(app),
              var shortcut = shortcuts().first(where: { $0.id == offered.id }), resolve(message) else { return }
        actions.log("Chat: app icon chosen")
        shortcut.useAppIcon(app.trackId)
        save(shortcut, app: app, german: ShortcutReplies.isGerman(message.question ?? ""))
    }

    /// "B" right after results that wait for a choice: those results, still the newest answer, and the app it picks.
    private func typedIconChoice(_ text: String) -> (Message, AppStoreIcon.App)? {
        guard let open = messages.last(where: { $0.role == .assistant }), case .chooseAppIcon(_, let apps) = open.card,
              let index = AppStoreIcon.index(ofLetter: text, count: apps.count) else { return nil }
        return (open, apps[index])
    }

    private func save(_ shortcut: AppShortcut, app: AppStoreIcon.App?, german: Bool) {
        do {
            try actions.saveShortcut(shortcut, nil)
            messages.append(Message(role: .assistant, text: ShortcutReplies.iconSet(shortcut, app: app, german: german),
                                    instant: ShortcutReplies.iconSetPill(shortcut, german: german)))
        } catch {
            fail(error.localizedDescription)
        }
    }

    // MARK: Shortcuts

    private var shortcutRefs: [MiniAppRef] {
        shortcuts().map { MiniAppRef(id: $0.id, name: $0.name) }
    }

    /// Adds, changes, pins and opens right away; a delete shows a card first.
    private func manageShortcut(_ command: ShortcutCommand, question: String) {
        let german = ShortcutReplies.isGerman(question)
        let all = shortcuts()
        actions.log("Chat: shortcut \(command.action.rawValue)")
        switch ShortcutPlanner.plan(command, shortcuts: all, miniApps: apps()) {
        case .add(let shortcut, let place):
            add(shortcut, place, german: german)
        case .unknownApp(let shortcut, let place):
            messages.append(Message(role: .assistant, text: ShortcutReplies.askFallback(shortcut, german: german),
                                    card: .confirmFallback(shortcut, place), question: question))
        case .exists(let shortcut, let place):
            guard let place else {
                return messages.append(Message(role: .assistant, text: ShortcutReplies.exists(shortcut, german: german)))
            }
            pin(.shortcut(shortcut.id), name: shortcut.name, place, on: true, german: german)
        case .update(let shortcut):
            do {
                try actions.saveShortcut(shortcut, nil)
                messages.append(Message(role: .assistant, text: ShortcutReplies.updated(shortcut, german: german),
                                        instant: ShortcutReplies.updatedPill(shortcut, german: german)))
            } catch {
                fail(error.localizedDescription)
            }
        case .confirmDelete(let shortcut):
            messages.append(Message(role: .assistant, text: ShortcutReplies.confirmDelete(shortcut, german: german),
                                    card: .confirmDeleteShortcut(shortcut)))
        case .open(let shortcut):
            messages.append(Message(role: .assistant, text: "Opening “\(shortcut.name)” …",
                                    instant: ShortcutReplies.openingPill(shortcut.name, german: german)))
            actions.openShortcut(shortcut)
        case .pin(let ref, let name, let place):
            pin(ref, name: name, place, on: true, german: german)
        case .unpin(let ref, let name, let place):
            pin(ref, name: name, place, on: false, german: german)
        case .notFound(let name):
            messages.append(Message(role: .assistant, text: ShortcutReplies.notFound(name, shortcuts: all, german: german)))
        case .badLink(let link):
            messages.append(Message(role: .assistant, text: ShortcutReplies.badLink(link, german: german)))
        }
    }

    /// Saves a new shortcut and pins it when asked.
    private func add(_ shortcut: AppShortcut, _ place: PinPlace?, german: Bool) {
        do {
            try actions.saveShortcut(shortcut, nil)
        } catch {
            return fail(error.localizedDescription)
        }
        var text = ShortcutReplies.added(shortcut, pinned: nil, german: german)
        var pinFailed = false
        if let place {
            do {
                try actions.setPin(.shortcut(shortcut.id), place, true)
                text = ShortcutReplies.added(shortcut, pinned: place, german: german)
            } catch {
                text += " " + error.localizedDescription
                pinFailed = true
            }
        }
        // A Shortcuts-app fallback comes with a setup step to read.
        var needsSetup = false
        if case .shortcut = shortcut.target { needsSetup = true }
        let instant = pinFailed || needsSetup ? nil : ShortcutReplies.addedPill(shortcut, pinned: place, german: german)
        messages.append(Message(role: .assistant, text: text, instant: instant))
    }

    /// The open fallback proposal, when it is the newest answer.
    private var openFallback: Message? {
        guard let last = messages.last(where: { $0.role == .assistant }), case .confirmFallback = last.card else { return nil }
        return last
    }

    /// Yes to the Shortcuts-app fallback, tapped or typed.
    func confirmFallback(in message: Message) {
        guard case .confirmFallback(let shortcut, let place) = message.card, resolve(message) else { return }
        actions.log("Chat: shortcut fallback confirmed")
        var fresh = shortcut
        fresh.id = AppShortcut.makeID(name: shortcut.name, existing: Set(shortcuts().map(\.id)))
        add(fresh, place, german: ShortcutReplies.isGerman(message.question ?? ""))
    }

    private func pin(_ ref: PinRef, name: String, _ place: PinPlace, on: Bool, german: Bool) {
        do {
            try actions.setPin(ref, place, on)
            messages.append(Message(role: .assistant, text: on ? ShortcutReplies.pinned(name, to: place, german: german)
                                        : ShortcutReplies.unpinned(name, from: place, german: german),
                                    instant: ShortcutReplies.pinPill(name, place, on: on, german: german)))
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func confirmDeleteShortcut(_ shortcut: AppShortcut, in message: Message) {
        guard shortcuts().contains(where: { $0.id == shortcut.id }), resolve(message) else { return }
        actions.log("Chat: shortcut delete confirmed")
        do {
            try actions.deleteShortcut(shortcut)
            messages.append(Message(role: .assistant, text: "“\(shortcut.name)” deleted."))
        } catch {
            fail("“\(shortcut.name)” could not be deleted: \(error.localizedDescription)")
        }
    }

    /// Takes the card off its message so it cannot be tapped twice.
    private func resolve(_ message: Message) -> Bool {
        guard let index = messages.firstIndex(where: { $0.id == message.id }), messages[index].card != nil else { return false }
        messages[index].card = nil
        return true
    }
}
