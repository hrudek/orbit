import Foundation
import Observation

struct ChatActions {
    var build: @MainActor (MiniAppRef?, String) -> Void = { _, _ in }
    var open: @MainActor (MiniAppRef) -> Void = { _ in }
    var delete: @MainActor (MiniAppRef) async throws -> Void = { _ in }
    var log: @MainActor (String) -> Void = { _ in }
    var saveShortcut: @MainActor (AppShortcut, PinPlace?) throws -> Void = { _, _ in }
    var deleteShortcut: @MainActor (AppShortcut) throws -> Void = { _ in }
    var openShortcut: @MainActor (AppShortcut) -> Void = { _ in }
    var setPin: @MainActor (PinRef, PinPlace, Bool) throws -> Void = { _, _, _ in }
    var searchAppIcons: @MainActor (String) async throws -> [AppStoreIcon.App] = { _ in [] }
}

@MainActor
@Observable
final class ChatSession: Identifiable {
    struct Message: Identifiable, Equatable {
        enum Role: Equatable { case user, assistant }

        let id = UUID()
        var role: Role
        var text: String
        var readings: [DataReading] = []
        var failed = false
        var card: Card?
        var question: String?
        var instant: String?

        var sources: [String] {
            readings.filter { $0.status == .ok }.map(\.label)
        }

        var missingAccess: [Permission] {
            var seen = Set<Permission>()
            return readings.filter { $0.status == .noAccess }.compactMap(\.permission).filter { seen.insert($0).inserted }
        }

        var canBecomeMiniApp: Bool {
            role == .assistant && !failed && card == nil && question != nil
        }
    }

    enum Card: Equatable {
        case confirmDelete(MiniAppRef)
        case confirmDeleteShortcut(AppShortcut)
        case choose(MiniAppAction, [MiniAppRef])
        case confirmExecutor(ChatConfirmation)
        case chooseAppIcon(AppShortcut, [AppStoreIcon.App])
        case confirmFallback(AppShortcut, PinPlace?)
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
    @ObservationIgnored private let synced: @MainActor () -> Bool
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var run: UUID?
    @ObservationIgnored private var confirmations: [UUID: CheckedContinuation<Bool, Never>] = [:]
    @ObservationIgnored private let makeFastEngine: (@MainActor () throws -> any ChatEngine)?
    private(set) var routing = false
    private(set) var handedOff = false

    init(apps: @escaping @MainActor () -> [MiniAppRef], shortcuts: @escaping @MainActor () -> [AppShortcut] = { [] },
         synced: @escaping @MainActor () -> Bool = { false },
         makeFastEngine: (@MainActor () throws -> any ChatEngine)? = nil,
         makeEngine: @escaping @MainActor () throws -> any ChatEngine) {
        self.apps = apps
        self.shortcuts = shortcuts
        self.synced = synced
        self.makeFastEngine = makeFastEngine
        self.makeEngine = makeEngine
    }

    var isWorking: Bool { phase != .idle }

    var silentSuccess: String? {
        guard !isWorking, messages.count == 2, messages[0].role == .user, messages[1].role == .assistant,
              !messages[1].failed, messages[1].card == nil else { return nil }
        return messages[1].instant
    }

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

    func sendInput() {
        guard canSend else { return }
        let text = input
        input = ""
        send(text)
    }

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

    private func toolEngine() -> (any ChatEngine)? {
        guard let makeFastEngine else { return nil }
        let engine = messages.count == 1 ? try? makeFastEngine() : try? makeEngine()
        return engine?.callsTools == true ? engine : nil
    }

    private func routeByRules(_ text: String) -> Task<Void, Never>? {
        switch PromptRouter.intent(of: text, apps: apps(), shortcuts: shortcutRefs) {
        case .build:
            build(nil, text)
            return nil
        case .change(let app):
            build(app, text)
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

    func askToConfirm(_ confirmation: ChatConfirmation, run: UUID) async -> Bool {
        guard run == self.run else { return false }
        let message = Message(role: .assistant, text: confirmation.text, card: .confirmExecutor(confirmation))
        messages.append(message)
        actions.log("Chat: Executor write proposed")
        return await withCheckedContinuation { confirmations[message.id] = $0 }
    }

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
                build(app, instruction)
            } else {
                build(nil, instruction)
            }
        case .manage(let action, let name):
            if action == .delete, let notice = PromptRouter.deleteNotice(PromptWords(name).all) {
                messages.append(Message(role: .assistant, text: notice.text(german: DemoChat.isGerman(question))))
                return
            }
            let minimum = action == .delete && !PromptRouter.namesApp(PromptWords(name).all) ? 2 : 1
            manage(action, MiniAppResolver.resolve(name, in: apps(), minimumScore: minimum))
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

    var history: [ChatExchange] {
        messages.compactMap { message in
            guard message.role == .assistant, !message.failed, let question = message.question else { return nil }
            return ChatExchange(question: question, answer: message.text)
        }
    }

    private func build(_ app: MiniAppRef?, _ instruction: String) {
        actions.log(app == nil ? "Chat: build requested" : "Chat: change requested")
        handedOff = true
        messages.append(Message(role: .assistant, text: app.map { "Opening the builder for “\($0.name)” …" }
                                ?? "Opening the app builder …"))
        actions.build(app, instruction)
    }

    func makeMiniApp(from message: Message) {
        guard let question = message.question else { return }
        build(nil, Self.buildInstruction(question: question, readings: message.readings))
    }

    static func buildInstruction(question: String, readings: [DataReading]) -> String {
        let keys = readings.filter { $0.status != .unknownKey }.map(\.key)
        var text = "Build an app that answers: \(question)"
        if !keys.isEmpty { text += "\nUse these data keys: \(keys.joined(separator: ", "))." }
        return text
    }

    private func manage(_ action: MiniAppAction, _ target: MiniAppTarget) {
        actions.log(action == .delete ? "Chat: delete proposed" : "Chat: open requested")
        switch target {
        case .one(let app):
            perform(action, app)
        case .several(let apps):
            messages.append(Message(role: .assistant, text: "Several apps match. Which one?", card: .choose(action, apps)))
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
        }
    }

    func confirmation(for app: MiniAppRef) -> String {
        "Delete “\(app.name)” permanently? This deletes the app in Executor, with all its versions, and on this iPhone."
            + " Widgets that show it become empty."
    }

    func choose(_ app: MiniAppRef, in message: Message) {
        guard case .choose(let action, _) = message.card, resolve(message) else { return }
        perform(action, app)
    }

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

    func chooseAppIcon(_ app: AppStoreIcon.App, in message: Message) {
        guard case .chooseAppIcon(let offered, let apps) = message.card, apps.contains(app),
              var shortcut = shortcuts().first(where: { $0.id == offered.id }), resolve(message) else { return }
        actions.log("Chat: app icon chosen")
        shortcut.useAppIcon(app.trackId)
        save(shortcut, app: app, german: ShortcutReplies.isGerman(message.question ?? ""))
    }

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

    private var shortcutRefs: [MiniAppRef] {
        shortcuts().map { MiniAppRef(id: $0.id, name: $0.name) }
    }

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
        var needsSetup = false
        if case .shortcut = shortcut.target { needsSetup = true }
        let instant = pinFailed || needsSetup ? nil : ShortcutReplies.addedPill(shortcut, pinned: place, german: german)
        messages.append(Message(role: .assistant, text: text, instant: instant))
    }

    private var openFallback: Message? {
        guard let last = messages.last(where: { $0.role == .assistant }), case .confirmFallback = last.card else { return nil }
        return last
    }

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

    private func resolve(_ message: Message) -> Bool {
        guard let index = messages.firstIndex(where: { $0.id == message.id }), messages[index].card != nil else { return false }
        messages[index].card = nil
        return true
    }
}
