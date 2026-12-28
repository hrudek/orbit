import Foundation
import Testing

@Suite("Rex data stream")
struct RexStreamTests {
    private let nonce: UInt64 = 42
    private var resize: String { "\u{1b}_rex1;42;{\"type\":\"resize\",\"cols\":80,\"rows\":24}\u{1b}\\" }

    /// Neighboring bytes joined, so the way the input was cut does not matter.
    private func parse(_ chunks: [Data]) -> [RexStreamParser.Item] {
        var parser = RexStreamParser(nonce: nonce)
        var items: [RexStreamParser.Item] = []
        for item in chunks.flatMap({ parser.feed($0) }) {
            if case .bytes(let more) = item, case .bytes(let before)? = items.last {
                items[items.count - 1] = .bytes(before + more)
            } else {
                items.append(item)
            }
        }
        return items
    }

    @Test func separatesMessagesWhereverTheStreamIsCut() {
        let stream = Data("GHOSTSNP".utf8) + [0, 0x1b, 0xff] + Data("\(resize)hello \u{1b}[31mred".utf8)
        let expected: [RexStreamParser.Item] = [
            .bytes(Data("GHOSTSNP".utf8) + [0, 0x1b, 0xff]),
            .message(["type": "resize", "cols": 80, "rows": 24]),
            .bytes(Data("hello \u{1b}[31mred".utf8)),
        ]
        for cut in 0...stream.count {
            #expect(parse([stream.prefix(cut), stream.dropFirst(cut)]) == expected)
        }
        #expect(parse(stream.map { Data([$0]) }) == expected)
    }

    @Test func keepsLookAlikesOfPrograms() {
        let fake = Data(resize.replacingOccurrences(of: ";42;", with: ";43;").utf8)
        #expect(parse([fake]) == [.bytes(fake)])
    }

    @Test func aMessageThatNeverEndsIsReleased() {
        let endless = Data("\u{1b}_rex1;42;".utf8) + Data(repeating: 0x61, count: RexStreamParser.maxMessageBytes + 1)
        #expect(parse([endless]) == [.bytes(endless)])
    }

    @Test func handshakes() throws {
        let token = Data(0..<16)
        #expect(RexHandshake.hello(ticket: "AAECAwQFBgcICQoLDA0ODw") == [0x01] + token)
        #expect(RexHandshake.hello(ticket: "AAEC") == nil)
        #expect(RexHandshake.resume(token: token, received: 258) == [0x02] + token + [2, 1, 0, 0, 0, 0, 0, 0])
        let welcome = Data([0x81]) + token + Data([0, 0, 0, 0x60, 0xea, 0, 0, 42, 0, 0, 0, 0, 0, 0, 0x80])
        #expect(RexHandshake.answer(welcome) == .welcome(.init(token: token, nonce: 1 << 63 | 42)))
        #expect(RexHandshake.answer(Data([0x82, 3])) == .reject(reason: 3))
        #expect(RexHandshake.answer(Data([0x81, 3])) == nil)
    }
}

@Suite("Rex sessions")
struct RexModelTests {
    private func block(_ fields: [String: JSONValue]) throws -> RexBlock {
        try #require(RexBlock(json: .object(fields.merging(["block_id": "b"]) { $1 }), focused: "b"))
    }

    @Test func readsAView() throws {
        let session = RexSession(id: "s", label: "old", view: [
            "label": "work", "active_window_id": "w2", "windows": [
                ["window_id": "w1", "label": "logs", "layers": .null],
                ["window_id": "w2", "label": "editor", "focused_block_id": "b2", "layers": [
                    ["kind": "tiled", "blocks": [["block_id": "b1", "label": "shell", "creator_name": "com.superlogical.terminal"]]],
                    ["kind": "new-kind", "blocks": [["block_id": "b2", "creator_name": "com.example", "ui": ["terminal"]]]],
                ]],
            ]])
        #expect(session.label == "work")
        #expect(session.windows.map(\.isActive) == [false, true])
        #expect(session.windows[1].blocks.map(\.id) == ["b1", "b2"])
        #expect(session.windows[1].blocks.map(\.isTerminal) == [true, true])
        #expect(session.windows[1].blocks.map(\.isFocused) == [false, true])
    }

    @Test func blockStates() throws {
        #expect(try block([:]).state == .available)
        #expect(try block(["availability": ["state": "starting", "reason": "x"]]).state == .starting)
        #expect(try block(["availability": ["state": "later", "reason": "plugin_crashed"]]).state == .unavailable(reason: "plugin_crashed"))
        #expect(try block(["creator_name": "com.superlogical.fs"]).isTerminal == false)
    }

    @Test func programStatus() {
        #expect(RexBlock.program(records: nil) == nil)
        #expect(RexBlock.program(records: [["state": "working"], ["id": "a", "state": "error"]]) == .working)
        #expect(RexBlock.program(records: [["id": "a", "state": "done"], ["id": "b", "state": "blocked"]]) == .blocked)
        #expect(RexBlock.program(records: [["state": "new-state"]]) == .idle)
    }

    @Test func theBridgeCommandSurvivesEveryLoginShell() {
        let command = RexBridge.command()
        #expect(command.hasPrefix("exec sh -c '") && command.hasSuffix("'"))
        #expect(!command.dropFirst("exec sh -c '".count).dropLast().contains { $0 == "'" || $0 == "\\" })
        #expect(command.contains("--autostart=false"))
    }
}

/// A Rex server in memory with one session and one terminal. It records the calls and can drop its sockets.
private actor FakeRex: RexDialer {
    struct Call: Equatable { var method: String, payload: JSONValue }

    private(set) var calls: [Call] = []
    private(set) var hellos: [JSONValue] = []
    private(set) var handshakes: [Data] = []
    private var control: FakeSocket?
    private var data: FakeSocket?
    private var stream = Data()
    /// Runs these methods but drops the connection instead of answering, once each.
    private var dropsAfter: Set<String> = []
    private var failure: (any Error)?
    private var revision = 69
    private var forgetsStreams = false
    private var forgetsClients = false
    private var actions: [String: @Sendable () async -> Void] = [:]
    private var missing: Set<String> = []

    func drop(after method: String) { dropsAfter.insert(method) }
    func fail(with error: (any Error)?) { failure = error }
    func speak(revision: Int, without methods: Set<String>) { (self.revision, missing) = (revision, methods) }
    /// Runs once while the client waits for the answer to this method.
    func during(_ method: String, _ action: @escaping @Sendable () async -> Void) { actions[method] = action }
    func forgetClients() { forgetsClients = true }
    func forgetStreams() { forgetsStreams = true }
    func written() -> [String] {
        calls.filter { $0.method.hasSuffix(".write") }.compactMap { $0.payload["args"]?["data"]?.string }
    }
    func count(_ method: String) -> Int { calls.count { $0.method == method } }

    func dropAll() {
        control?.end()
        data?.end()
    }

    func print(_ text: String) {
        stream += Data(text.utf8)
        data?.deliver(.binary(Data(text.utf8)))
    }

    func closeData(code: Int, reason: String = "") { data?.deliver(.closed(code: code, reason: reason)) }
    func event(_ json: JSONValue) { reply(["type": "event", "seq": 1, "payload": json]) }

    nonisolated func check() async -> Bool { true }

    func open(_ endpoint: RexEndpoint) async throws -> any RexSocket {
        if let failure { throw failure }
        let socket = FakeSocket()
        socket.onSend = { [weak self, weak socket] message in
            guard let self, let socket else { return }
            Task { await self.received(message, on: socket, endpoint) }
        }
        return socket
    }

    private func reply(_ json: JSONValue, on socket: FakeSocket? = nil) {
        (socket ?? control)?.deliver(.text(String(decoding: try! json.encoded(), as: UTF8.self)))
    }

    private func received(_ message: RexSocketMessage, on socket: FakeSocket, _ endpoint: RexEndpoint) async {
        switch message {
        case .text(let text):
            let json = try! JSONValue.decode(Data(text.utf8))
            if json["type"] == "hello" {
                hellos.append(json)
                control = socket
                reply(["type": "welcome", "protocol": "rex.control.v1", "api_revision": .int(revision),
                       "limits": ["max_message_bytes": 1_048_576],
                       "client": ["id": "c", "reconnect_token": .string("token-\(hellos.count)"),
                                  "resumed": .bool(json["reconnect_token"] != nil && !forgetsClients)]], on: socket)
            } else {
                await answer(json, on: socket)
            }
        case .binary(let bytes):
            handshakes.append(bytes)
            if bytes[0] == 0x02, forgetsStreams {
                forgetsStreams = false
                return socket.deliver(.binary(Data([0x82, 0x01])))
            }
            data = socket
            socket.deliver(.binary(Data([0x81]) + Data(repeating: UInt8(handshakes.count), count: 16) + Data(count: 7) + Data([42]) + Data(count: 7)))
            let received = bytes[0] == 0x02 ? bytes.suffix(8).reversed().reduce(0) { $0 << 8 | Int($1) } : 0
            if received < stream.count { socket.deliver(.binary(Data(stream.dropFirst(received)))) }
        case .closed: socket.end()
        }
    }

    private func answer(_ json: JSONValue, on socket: FakeSocket) async {
        let method = json["method"]!.string!, id = json["id"]!
        calls.append(Call(method: method, payload: json["payload"] ?? .null))
        if let action = actions.removeValue(forKey: method) { await action() }
        if dropsAfter.remove(method) != nil { return dropAll() }
        if missing.contains(method) {
            return reply(["type": "response", "id": id, "error": ["code": "not_found", "message": "?", "status": 404]], on: socket)
        }
        let result: JSONValue = switch method {
        case "server.version": ["rex_version": "1.2.3"]
        case "session.list": ["sessions": [["session_id": "s", "label": "work"]]]
        case "session.view": ["windows": [["window_id": "w", "layers": [["blocks": [
            ["block_id": "b", "creator_name": "com.superlogical.terminal"]]]]]]]
        case "com.superlogical.terminal.title": ["title": "vim"]
        case "com.superlogical.terminal.program_status": ["records": [["state": "working"]]]
        case "session.create": ["session_id": "s", "initial_windows": [["window_id": "w", "block_ids": ["b"]]]]
        case "data.connect": ["ticket": "AAECAwQFBgcICQoLDA0ODw"]
        default: [:]
        }
        reply(["type": "response", "id": id, "seq": 0, "payload": result], on: socket)
    }
}

private final class FakeSocket: RexSocket, @unchecked Sendable {
    var onSend: (@Sendable (RexSocketMessage) -> Void)?
    private let messages: AsyncStream<RexSocketMessage>
    private let feed: AsyncStream<RexSocketMessage>.Continuation

    init() { (messages, feed) = AsyncStream.makeStream() }

    func receive() async throws -> RexSocketMessage? {
        for await message in messages { return message }
        try Task.checkCancellation()
        return nil
    }

    func send(_ message: RexSocketMessage) { onSend?(message) }
    func deliver(_ message: RexSocketMessage) { feed.yield(message) }
    func end() { feed.finish() }
}

// The whole test run keeps every core busy, so the limits are far above what a test needs.
@Suite("Rex client", .timeLimit(.minutes(3)))
struct RexClientTests {
    private let rex = FakeRex()
    private let address = RexBlockAddress(session: "s", block: "b")
    private let size = RexSize(columns: 80, rows: 24)

    private func online() async throws -> RexClient {
        let client = RexClient(dialer: rex, callTimeout: .seconds(120))
        try await client.connect()
        return client
    }

    private func eventually(_ condition: () async -> Bool) async throws {
        while !(await condition()) { try await Task.sleep(for: .milliseconds(5)) }
    }

    /// The next output bytes as text; other events are skipped.
    private func output(_ terminal: RexTerminal) async throws -> String? {
        while let event = try await terminal.next() {
            if case .output(let data) = event { return String(decoding: data, as: UTF8.self) }
        }
        return nil
    }

    @Test func listsWithoutJoining() async throws {
        let client = try await online()
        let sessions = try await client.sessions()
        let block = try #require(sessions.first?.windows.first?.blocks.first)
        #expect(sessions.map(\.label) == ["work"])
        #expect(block.title == "vim" && block.program == .working)
        #expect(await rex.count("session.attach") == 0)
        #expect(await client.server == RexServerInfo(version: "1.2.3", revision: 69))
        await client.close()
    }

    @Test func anOlderServerJustSaysLess() async throws {
        await rex.speak(revision: 37, without: ["server.version", "com.superlogical.terminal.program_status"])
        let client = try await online()
        #expect(await client.server == RexServerInfo(version: nil, revision: 37))
        let block = try #require(try await client.sessions().first?.windows.first?.blocks.first)
        #expect(block.title == "vim" && block.program == nil)
        await client.close()
    }

    @Test func continuesTheStreamAfterTheLastByte() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        #expect(try await terminal.next() == .reset)
        await rex.print("one ")
        #expect(try await output(terminal) == "one ")
        await rex.dropAll()
        await rex.print("two")
        #expect(try await output(terminal) == "two")
        #expect(await rex.handshakes.last == [0x02] + Data(repeating: 1, count: 16) + [4, 0, 0, 0, 0, 0, 0, 0])
        // The size is sent again; the resumed client did not claim the block a second time.
        try await eventually { await rex.count("com.superlogical.terminal.resize") == 2 }
        #expect(await rex.hellos.last?["reconnect_token"] == "token-1")
        #expect(await rex.count("session.own_block") == 1)
        await client.close()
    }

    @Test func startsOverWhenTheServerForgotTheStream() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        #expect(try await terminal.next() == .reset)
        await rex.print("one")
        #expect(try await output(terminal) == "one")
        await rex.forgetStreams()
        await rex.dropAll()
        #expect(try await terminal.next() == .reset)
        #expect(try await output(terminal) == "one")
        await client.close()
    }

    @Test func typedTextWaitsForTheConnectionInOrder() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.fail(with: SSHError.unreachable("no network"))
        await rex.dropAll()
        try await eventually { await client.state != .online }
        for letter in ["a", "b", "c"] { terminal.send(letter) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(await rex.written().isEmpty)
        await rex.fail(with: nil)
        await client.wake()
        try await eventually { await rex.written().joined() == "abc" }
        await client.close()
    }

    @Test func neverRepeatsTextWithAnUnknownOutcome() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.drop(after: "com.superlogical.terminal.write")
        terminal.send("rm file\n")
        for await text in terminal.uncertainInput {
            #expect(text == "rm file\n")
            break
        }
        terminal.takeInputAgain()
        terminal.send("ls\n")
        try await eventually { await rex.written().contains("ls\n") }
        #expect(await rex.written() == ["rm file\n", "ls\n"])
        await client.close()
    }

    @Test func textBehindAnUnknownOutcomeIsNotSentWithoutIt() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.during("com.superlogical.terminal.write") {
            terminal.send("rest\n")
            await rex.fail(with: SSHError.unreachable("no network"))
            await rex.dropAll()
        }
        terminal.send("start ")
        var text = ""
        for await part in terminal.uncertainInput {
            text += part
            if text.hasSuffix("\n") { break }
        }
        #expect(text == "start rest\n")
        #expect(await !rex.written().joined().contains("rest"))
        await client.close()
    }

    /// Keys keep coming while the connection drops, faster than the screen can know.
    @Test(arguments: 0..<10) func nothingIsSentBehindALostStart(_: Int) async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.drop(after: "com.superlogical.terminal.write")
        terminal.send("rm -r old")
        for _ in 0..<200 {
            terminal.send("x")
            try await Task.sleep(for: .microseconds(500))
        }
        try await eventually { await client.state == .online }
        #expect(await rex.written().dropFirst().joined().isEmpty)
        await client.close()
        var shown = ""
        for await part in terminal.uncertainInput { shown += part }
        #expect(shown == "rm -r old" + String(repeating: "x", count: 200))
    }

    @Test func creatingASessionIsRepeatedWithTheSameKey() async throws {
        let client = try await online()
        await rex.drop(after: "session.create")
        #expect(try await client.createSession(label: "new") == address)
        let keys = await rex.calls.filter { $0.method == "session.create" }.map { $0.payload["idempotency_key"] }
        #expect(keys.count == 2 && keys[0] == keys[1] && keys[0] != nil)
        await client.close()
    }

    @Test func detachingOnlyLetsGo() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await #expect(throws: RexError.alreadyAttached) { try await client.attach(address, size: size) }
        await terminal.detach()
        #expect(try await terminal.next() == nil)
        await client.close()
        let methods = Set(await rex.calls.map(\.method))
        #expect(methods.isSuperset(of: ["session.disown_block", "session.detach"]))
        #expect(methods.isDisjoint(with: ["session.destroy", "session.close_window", "session.close_layer", "block.close", "server.stop"]))
    }

    private func columns() async -> [JSONValue?] {
        await rex.calls.filter { $0.method.hasSuffix(".resize") }.map { $0.payload["args"]?["columns"] }
    }

    /// Takes the network away and waits until the client noticed.
    private func goOffline(_ client: RexClient) async throws {
        await rex.fail(with: SSHError.unreachable("no network"))
        await rex.dropAll()
        try await eventually { await client.state != .online }
    }

    private func goOnline(_ client: RexClient) async throws {
        await rex.fail(with: nil)
        try await eventually {
            await client.wake()
            return await client.state == .online
        }
    }

    @Test(arguments: [false, true])
    func detachingOfflineGivesTheSizeBackLater(isForgotten: Bool) async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        try await goOffline(client)
        await terminal.detach()
        #expect(await rex.count("session.disown_block") == 0)
        if isForgotten { await rex.forgetClients() }
        try await goOnline(client)
        #expect(await rex.count("session.disown_block") == 1)
        #expect(await rex.count("session.detach") == 1)
        #expect(await rex.count("session.own_block") == 1)
        let again = try await client.attach(address, size: size)
        #expect(try await again.next() == .reset)
        await client.close()
    }

    @Test func detachingWhileTheTerminalIsRestoredGivesTheSizeBack() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.forgetClients()
        await rex.during("session.own_block") { await terminal.detach() }
        try await goOffline(client)
        try await goOnline(client)
        #expect(await rex.calls.last { $0.method.hasSuffix("own_block") }?.method == "session.disown_block")
        await client.close()
    }

    @Test func givingTheSizeBackIsRepeatedAfterADrop() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.drop(after: "session.disown_block")
        await terminal.detach()
        try await eventually { await client.state == .online }
        #expect(await rex.count("session.disown_block") == 2)
        await client.close()
    }

    @Test(arguments: ["session.attach_all", "session.own_block", "com.superlogical.terminal.resize"])
    func aResizeDuringTheRestoreWins(step: String) async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.forgetClients()
        await rex.during(step) { await terminal.resize(RexSize(columns: 77, rows: 11)) }
        try await goOffline(client)
        try await goOnline(client)
        #expect(await columns().last == 77)
        await client.close()
    }

    @Test func aResizeWithoutAnAnswerCanBeRepeated() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        await rex.speak(revision: 69, without: ["com.superlogical.terminal.resize"])
        await terminal.resize(RexSize(columns: 90, rows: 24))
        await terminal.resize(RexSize(columns: 90, rows: 24))
        #expect(await columns() == [80, 90, 90])
        await client.close()
    }

    @Test(arguments: [false, true])
    func waitingTextIsHandedBackAtTheEnd(clientFails: Bool) async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        try await goOffline(client)
        let long = String(repeating: "x", count: 5000)
        terminal.send("a")
        terminal.send(long)
        if clientFails {
            await rex.fail(with: SSHError.hostKeyRejected)
            await client.wake()
        } else {
            await client.close()
        }
        var text = ""
        for await part in terminal.uncertainInput { text += part }
        #expect(text == "a" + long)
        #expect(await rex.written().isEmpty)
        await client.close()
    }

    @Test func aNewReaderTakesOverFromACancelledOne() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        let started = AsyncStream<Void>.makeStream()
        await rex.during("data.connect") {
            started.continuation.yield()
            try? await Task.sleep(for: .milliseconds(100))
        }
        let old = Task { try await terminal.next() }
        for await _ in started.stream { break }
        old.cancel()
        let new = Task { try await terminal.next() }
        await #expect(throws: CancellationError.self) { try await old.value }
        #expect(try await new.value == .reset)
        await rex.print("one")
        #expect(try await terminal.next() == .output(Data("one".utf8)))
        await client.close()
    }

    @Test func aBlockCanBeOpenedAgainAndKeepsTheLastSize() async throws {
        let client = try await online()
        let first = try await client.attach(address, size: size)
        await first.detach()
        let second = try await client.attach(address, size: size)
        // The old one ends without letting go of the new one.
        #expect(try await first.next() == nil)
        await withTaskGroup(of: Void.self) { group in
            for columns in 81...90 { group.addTask { await second.resize(RexSize(columns: columns, rows: 24)) } }
        }
        await second.resize(RexSize(columns: 100, rows: 24))
        let sizes = await rex.calls.filter { $0.method.hasSuffix(".resize") }.map { $0.payload["args"]?["columns"] }
        #expect(sizes.last == 100)
        await client.close()
    }

    @Test func aClosedBlockEndsTheTerminal() async throws {
        let client = try await online()
        let terminal = try await client.attach(address, size: size)
        #expect(try await terminal.next() == .reset)
        await rex.closeData(code: 4000, reason: "block closed")
        #expect(try await terminal.next() == nil)
        #expect(await client.state == .online)
        await client.close()
    }

    @Test func givesUpWhenTheUserMustDecide() async throws {
        let client = try await online()
        let key = SSHHostKey(line: "ssh-ed25519 AAAA")
        await rex.fail(with: SSHError.hostKeyChanged(known: key, offered: key))
        await rex.dropAll()
        for await update in client.updates {
            if case .state(.failed) = update { break }
        }
        #expect(await client.state == .failed(.ssh(.hostKeyChanged(known: key, offered: key))))
        await #expect(throws: RexError.offline) { try await client.sessions() }
        await client.close()
    }

    @Test func announcesChangesOnceUntilReadAgain() async throws {
        let client = try await online()
        var updates = client.updates.makeAsyncIterator()
        #expect(await updates.next() == .state(.connecting))
        #expect(await updates.next() == .state(.online))
        #expect(await updates.next() == .sessionsChanged)
        _ = try await client.sessions()
        for _ in 0..<3 { await rex.event(["type": "session_created", "payload": [:]]) }
        #expect(await updates.next() == .sessionsChanged)
        _ = try await client.call("server.version") // the other two events came before its answer
        await client.close()
        #expect(await updates.next() == .state(.closed))
        #expect(await updates.next() == nil)
    }
}
