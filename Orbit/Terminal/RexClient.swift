import Foundation

/// A client of one machine's Rex server. It reconnects by itself after a drop and brings its open terminals back.
/// Nothing here stops a server or ends a session, window or block: `close` and `RexTerminal.detach` only let go.
actor RexClient {
    enum State: Equatable, Sendable {
        case idle
        case connecting
        case online
        /// Counts the attempts since the last connection.
        case reconnecting(attempt: Int)
        /// Trying again needs the user, for example after a changed host key. The terminals ended; `connect` starts over.
        case failed(Failure)
        case closed
    }

    enum Failure: Equatable, Sendable {
        case ssh(SSHError)
        case rex(RexError)
    }

    enum Update: Equatable, Sendable {
        case state(State)
        /// Something `sessions()` reports changed. Sent once until it is called again.
        case sessionsChanged
    }

    /// Who decides the size of a terminal that several clients show.
    enum SizeClaim: String, Sendable {
        /// This client at once; when it detaches, the size goes back to the client that had it.
        case take
        /// This client only while no other has it.
        case request
    }

    static let revision = 69

    nonisolated let updates: AsyncStream<Update>
    private(set) var state = State.idle
    private(set) var server: RexServerInfo?

    private final class Attachment {
        weak var terminal: RexTerminal?
        var size: RexSize
        /// The size the server confirmed on this connection.
        var sentSize: RexSize?
        /// The block was claimed on this connection; before that the server ignores a size.
        var isClaimed = false
        /// Requests run side by side on the server, so only one size is on its way at a time.
        var sendsSize = false

        init(_ terminal: RexTerminal, size: RexSize) {
            self.terminal = terminal
            self.size = size
        }
    }

    private let dialer: any RexDialer
    private let newestRevision: Int
    private let callTimeout: Duration
    private let report: AsyncStream<Update>.Continuation
    private var socket: (any RexSocket)?
    private var token: String?
    private var maxMessageBytes = 65536
    private var pending: [String: CheckedContinuation<JSONValue, any Error>] = [:]
    private var lastID = 0
    private var attachments: [RexBlockAddress: Attachment] = [:]
    /// Closed here, but the server has not confirmed yet that their size went back.
    private var leaving: Set<RexBlockAddress> = []
    private var leaveTask: Task<Void, Never>?
    private var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private var supervisor: Task<Void, Never>?
    private var pause: Task<Void, any Error>?
    private var announcedChange = false

    init(dialer: any RexDialer, newestRevision: Int = RexClient.revision, callTimeout: Duration = .seconds(20)) {
        self.dialer = dialer
        self.newestRevision = newestRevision
        self.callTimeout = callTimeout
        (updates, report) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(32))
    }

    // MARK: Connection

    /// Opens the connection. Throws when the first attempt fails; later drops are repaired in the background.
    func connect() async throws {
        switch state {
        case .idle, .failed: break
        case .connecting, .online, .reconnecting: return try await waitUntilOnline()
        case .closed: throw RexError.offline
        }
        set(.connecting)
        do {
            let reader = try await open()
            supervisor = Task { await self.supervise(reader) }
        } catch {
            if state != .closed { set(.idle) }
            throw error
        }
    }

    /// Call when the app returns to the foreground: tries again at once, or checks that the connection still works.
    func wake() async {
        if case .reconnecting = state {
            pause?.cancel()
        } else if state == .online {
            _ = await dialer.check()
        }
    }

    /// Leaves the server; its sessions keep running.
    func close() {
        guard state != .closed else { return }
        set(.closed)
        socket?.send(.closed(code: 1000, reason: ""))
        dropped()
        pause?.cancel()
        supervisor?.cancel()
        endTerminals()
        report.finish()
    }

    private func endTerminals() {
        for attachment in attachments.values { attachment.terminal?.end() }
        // A later `connect` can resume this client, which would own them again.
        leaving.formUnion(attachments.keys)
        attachments = [:]
    }

    private func set(_ state: State) {
        guard self.state != state else { return }
        self.state = state
        report.yield(.state(state))
        switch state {
        case .connecting, .reconnecting: return
        case .idle, .online, .failed, .closed: break
        }
        for waiter in waiters.values {
            if state == .online { waiter.resume() } else { waiter.resume(throwing: RexError.offline) }
        }
        waiters = [:]
    }

    private func supervise(_ first: Task<Void, Never>) async {
        var reader = first
        while true {
            await reader.value
            dropped()
            var attempt = 0
            var next: Task<Void, Never>?
            while next == nil {
                guard state != .closed else { return }
                attempt += 1
                set(.reconnecting(attempt: attempt))
                if attempt > 1 { await wait(before: attempt) }
                guard state != .closed else { return }
                do {
                    next = try await open()
                } catch {
                    guard state != .closed else { return }
                    let failure: Failure? = switch error {
                    case let error as SSHError where error.needsUser: .ssh(error)
                    case let error as RexError where error.needsUser: .rex(error)
                    default: nil
                    }
                    if let failure {
                        endTerminals()
                        return set(.failed(failure))
                    }
                }
            }
            reader = next!
        }
    }

    private func wait(before attempt: Int) async {
        let pause = Task { try await Task.sleep(for: .milliseconds(min(15000, 250 << min(attempt, 6)))) }
        self.pause = pause
        _ = try? await pause.value
        self.pause = nil
    }

    private func dropped() {
        socket = nil
        for attachment in attachments.values { (attachment.isClaimed, attachment.sentSize) = (false, nil) }
        let calls = pending
        pending = [:]
        for call in calls.values { call.resume(throwing: RexError.interrupted) }
    }

    /// Connects, restores the attachments and returns the task that reads until the connection drops.
    private func open() async throws -> Task<Void, Never> {
        let socket = try await dialer.open(.control)
        var hello: JSONValue = ["type": "hello", "api_revision": .int(newestRevision), "api_min_revision": 0,
                                "client": ["kind": "app", "platform": "ios", "name": "Orbit"]]
        if let token, case .object(var fields) = hello {
            fields["reconnect_token"] = .string(token)
            hello = .object(fields)
        }
        socket.send(.text(try hello.text()))
        let welcome: JSONValue
        do {
            welcome = try await withThrowingTaskGroup(of: JSONValue.self) { group in
                group.addTask { try await Self.welcome(from: socket) }
                group.addTask { [callTimeout] in
                    try await Task.sleep(for: callTimeout)
                    throw RexError.timedOut
                }
                defer { group.cancelAll() }
                return try await group.next()!
            }
        } catch {
            socket.send(.closed(code: 1000, reason: ""))
            throw error
        }
        guard state != .closed else {
            socket.send(.closed(code: 1000, reason: ""))
            throw RexError.offline
        }
        token = welcome["client"]?["reconnect_token"]?.string
        maxMessageBytes = min(welcome["limits"]?["max_message_bytes"]?.int ?? 65536, 1 << 20)
        let resumed = welcome["client"]?["resumed"]?.bool == true
        self.socket = socket
        let reader = Task { await self.read(socket) }
        do {
            try await restore(resumed: resumed, revision: welcome["api_revision"]?.int ?? 0)
        } catch {
            socket.send(.closed(code: 1001, reason: ""))
            reader.cancel()
            dropped()
            throw error
        }
        guard state != .closed else { throw RexError.offline }
        set(.online)
        changed()
        return reader
    }

    private static func welcome(from socket: any RexSocket) async throws -> JSONValue {
        switch try await socket.receive() {
        case .text(let text)?:
            let message = try JSONValue.decode(Data(text.utf8))
            guard message["type"]?.string == "welcome", message["protocol"]?.string == RexEndpoint.control.subprotocol else {
                throw RexError.unexpectedAnswer
            }
            return message
        case .closed(1008, let reason)?: throw RexError.incompatible(reason)
        case .binary?, .closed?: throw RexError.unexpectedAnswer
        case nil: throw RexError.interrupted
        }
    }

    private func restore(resumed: Bool, revision: Int) async throws {
        let version = try? await call("server.version")
        server = RexServerInfo(version: version?["rex_version"]?.string, revision: revision)
        // Events of every session without joining one. `all` includes the titles.
        _ = try await call("session.attach_all", ["event_scope": "all"])
        for session in Set(attachments.keys.map(\.session)) {
            do {
                _ = try await call("session.attach", ["session_id": .string(session)])
            } catch RexError.server(_, _, let status) where status == 404 {
                for (address, attachment) in attachments where address.session == session {
                    attachment.terminal?.end()
                    attachments[address] = nil
                }
            }
        }
        for (address, attachment) in attachments where attachments[address] === attachment {
            do {
                // A resumed client has its blocks back already. Otherwise do not take the size from whoever works now.
                if !resumed { try await claim(address, .request) }
            } catch RexError.server {
                // The block closed meanwhile; its stream reports that.
            }
            attachment.isClaimed = true
            do {
                try await sendSize(of: attachment, to: address)
            } catch RexError.server {}
        }
        // Last, so it includes what was closed during the steps above.
        try await leaveBlocks()
    }

    // MARK: Messages

    private func read(_ socket: any RexSocket) async {
        while let message = try? await socket.receive() {
            guard case .text(let text) = message else {
                if case .closed = message { return }
                continue
            }
            guard let json = try? JSONValue.decode(Data(text.utf8)) else { continue }
            switch json["type"]?.string {
            case "response": answer(json)
            case "event": if let event = json["payload"] { handle(event) }
            default: break
            }
        }
    }

    private func answer(_ json: JSONValue) {
        guard let id = json["id"]?.string, let call = pending.removeValue(forKey: id) else { return }
        if let error = json["error"], error != .null {
            call.resume(throwing: RexError.server(code: error["code"]?.string ?? "internal",
                                                  message: error["message"]?.string ?? "",
                                                  status: error["status"]?.int ?? 500))
        } else {
            call.resume(returning: json["payload"] ?? [:])
        }
    }

    private func handle(_ event: JSONValue) {
        let payload = event["payload"]
        switch event["type"]?.string {
        case "session_created", "session_destroyed", "session_moved": changed()
        case "session_event":
            let inner = payload?["event"]
            switch inner?["type"]?.string {
            case "session_view_changed", "session_label_changed", "block_availability_changed": changed()
            case "block_event":
                switch inner?["payload"]?["name"]?.string {
                case "title_changed", "program_status_changed", "program_status_removed": changed()
                default: break
                }
            default: break
            }
        default: break
        }
    }

    private func changed() {
        guard !announcedChange else { return }
        announcedChange = true
        report.yield(.sessionsChanged)
    }

    /// Throws `offline` when nothing was sent and `interrupted` when the outcome is unknown.
    func call(_ method: String, _ payload: JSONValue = [:]) async throws -> JSONValue {
        guard let socket else { throw RexError.offline }
        lastID += 1
        let id = String(lastID)
        let text = try JSONValue.object(["type": "request", "id": .string(id), "method": .string(method), "payload": payload]).text()
        guard text.utf8.count <= maxMessageBytes else {
            throw RexError.server(code: "too_large", message: "The request is too large.", status: 413)
        }
        let timer = Task { [callTimeout] in
            try await Task.sleep(for: callTimeout)
            self.expire(id)
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            socket.send(.text(text))
        }
    }

    private func expire(_ id: String) {
        pending.removeValue(forKey: id)?.resume(throwing: RexError.timedOut)
    }

    func callBlock(_ method: String, _ address: RexBlockAddress, _ args: JSONValue = [:]) async throws -> JSONValue {
        try await call("\(RexBlock.terminal).\(method)",
                       ["session_id": .string(address.session), "block_id": .string(address.block), "args": args])
    }

    /// Returns once the client is online; throws when it closed or gave up.
    func waitUntilOnline() async throws {
        if state == .online { return }
        guard state == .connecting || state.isReconnecting else { throw RexError.offline }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }

    // MARK: Sessions

    /// Every session with its windows and blocks. Joins none of them.
    func sessions() async throws -> [RexSession] {
        announcedChange = false
        let list = try await call("session.list")["sessions"]?.array ?? []
        return try await withThrowingTaskGroup(of: (Int, RexSession?).self) { group in
            for (index, entry) in list.enumerated() {
                guard let id = entry["session_id"]?.string else { continue }
                group.addTask { (index, try await self.session(id, label: entry["label"]?.string ?? "")) }
            }
            var found: [Int: RexSession] = [:]
            for try await (index, session) in group { found[index] = session }
            return found.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// Nil for a session that ended meanwhile.
    private func session(_ id: String, label: String) async throws -> RexSession? {
        let view: JSONValue
        do {
            view = try await call("session.view", ["session_id": .string(id)])
        } catch RexError.server(_, _, let status) where status == 404 {
            return nil
        }
        var session = RexSession(id: id, label: label, view: view)
        for window in session.windows.indices {
            for index in session.windows[window].blocks.indices {
                let block = session.windows[window].blocks[index]
                guard block.isTerminal, block.state == .available else { continue }
                let address = RexBlockAddress(session: id, block: block.id)
                async let titleAnswer = detail("title", address)
                async let statusAnswer = detail("program_status", address)
                let (title, status) = try await (titleAnswer, statusAnswer)
                let text = title?["title"]?.string ?? ""
                session.windows[window].blocks[index].title = text.isEmpty ? nil : text
                session.windows[window].blocks[index].program = RexBlock.program(records: status?["records"])
            }
        }
        return session
    }

    /// Nil when the server is too old for the method or the block just closed.
    private func detail(_ method: String, _ address: RexBlockAddress) async throws -> JSONValue? {
        do {
            return try await callBlock(method, address)
        } catch RexError.server {
            return nil
        }
    }

    /// Creates a session with one shell. Safe across a dropped connection: the key keeps the server from making two.
    func createSession(label: String? = nil) async throws -> RexBlockAddress {
        var arguments: [String: JSONValue] = [
            "idempotency_key": .string(UUID().uuidString),
            "initial_windows": .array([["layout": ["block": ["flavor": .string("\(RexBlock.terminal).shell")]]]]),
        ]
        if let label, !label.isEmpty { arguments["label"] = .string(String(label.prefix(128))) }
        var result: JSONValue?
        while result == nil {
            do {
                result = try await call("session.create", .object(arguments))
            } catch RexError.interrupted {
                try await waitUntilOnline()
            }
        }
        guard let session = result?["session_id"]?.string,
              let block = result?["initial_windows"]?.array?.first?["block_ids"]?.array?.first?.string else {
            throw RexError.unexpectedAnswer
        }
        return RexBlockAddress(session: session, block: block)
    }

    // MARK: Terminals

    func attach(_ address: RexBlockAddress, size: RexSize, claim mode: SizeClaim = .take) async throws -> RexTerminal {
        while state == .online, leaving.contains(where: { $0.session == address.session }) { await leaveInOrder() }
        guard state == .online else { throw RexError.offline }
        guard attachments[address] == nil else { throw RexError.alreadyAttached }
        let terminal = RexTerminal(address: address, client: self, dialer: dialer)
        let attachment = Attachment(terminal, size: size)
        attachments[address] = attachment
        do {
            _ = try await call("session.attach", ["session_id": .string(address.session)])
            try await claim(address, mode)
            attachment.isClaimed = true
            try await sendSize(of: attachment, to: address)
        } catch {
            await release(address, of: terminal)
            throw error
        }
        terminal.start()
        return terminal
    }

    private func claim(_ address: RexBlockAddress, _ mode: SizeClaim) async throws {
        _ = try await call("session.own_block", ["session_id": .string(address.session), "block_ids": [.string(address.block)],
                                                 "mode": .string(mode.rawValue)])
    }

    /// Sends the wanted size until the server has the last one. While one call does that, others leave it to it.
    private func sendSize(of attachment: Attachment, to address: RexBlockAddress) async throws {
        guard !attachment.sendsSize else { return }
        attachment.sendsSize = true
        defer { attachment.sendsSize = false }
        while attachment.isClaimed, attachments[address] === attachment, attachment.sentSize != attachment.size {
            let size = attachment.size
            attachment.sentSize = nil
            do {
                _ = try await callBlock("resize", address, ["columns": .int(max(1, size.columns)), "rows": .int(max(1, size.rows))])
                if attachment.isClaimed { attachment.sentSize = size }
            } catch {
                if attachment.size == size { throw error }
            }
        }
    }

    /// The last size wins, also when it comes while the client is offline or restores the terminal.
    func resize(_ address: RexBlockAddress, to size: RexSize) async {
        guard let attachment = attachments[address] else { return }
        attachment.size = size
        try? await sendSize(of: attachment, to: address)
    }

    /// Gives the size back and leaves the session when no other terminal of it is open here. Without a connection that
    /// happens on the next one.
    func release(_ address: RexBlockAddress, of terminal: RexTerminal) async {
        guard let attachment = attachments[address], attachment.terminal === terminal else { return }
        attachments[address] = nil
        leaving.insert(address)
        while state == .online, leaving.contains(address) { await leaveInOrder() }
    }

    private func leaveInOrder() async {
        let task = leaveTask ?? Task {
            try? await self.leaveBlocks()
            self.leaveTask = nil
        }
        leaveTask = task
        await task.value
    }

    /// Throws when the server did not answer; what is left stays in `leaving`.
    private func leaveBlocks() async throws {
        while let address = leaving.first {
            let session = JSONValue.string(address.session)
            // A refusal means that the block or session ended, or that this is a new client that never had it.
            do { _ = try await call("session.disown_block", ["session_id": session, "block_ids": [.string(address.block)]]) }
            catch RexError.server {}
            if !attachments.keys.contains(where: { $0.session == address.session }) {
                do { _ = try await call("session.detach", ["session_id": session]) } catch RexError.server {}
            }
            leaving.remove(address)
        }
    }

    func ticket(for address: RexBlockAddress) async throws -> String {
        let endpoint = RexEndpoint.terminalData
        let result = try await call("data.connect", [
            "session_id": .string(address.session), "block_id": .string(address.block),
            "data_ref_id": "terminal", "subprotocol": .string(endpoint.subprotocol),
        ])
        guard let ticket = result["ticket"]?.string else { throw RexError.unexpectedAnswer }
        return ticket
    }
}

private extension RexClient.State {
    var isReconnecting: Bool {
        if case .reconnecting = self { true } else { false }
    }
}

private extension JSONValue {
    func text() throws -> String { String(decoding: try encoded(), as: UTF8.self) }
}
