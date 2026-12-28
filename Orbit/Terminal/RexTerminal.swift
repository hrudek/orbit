import Foundation
import NIOConcurrencyHelpers

/// One open terminal of a Rex session: its output, its input and its size. It survives dropped connections.
/// Keep a strong reference while it is shown and call `detach` when it closes; the program in it keeps running.
final class RexTerminal: Sendable {
    enum Event: Equatable, Sendable {
        /// Start with a new emulator: the output that follows begins with a snapshot in Ghostty's format, whose decoder
        /// says where it ends and live output begins. Comes first, and again when a gap could not be filled.
        case reset
        case output(Data)
        case resized(RexSize)
        case theme(RexTheme)
        /// The program ended; the terminal may stay open.
        case exited(code: Int)
    }

    let address: RexBlockAddress
    /// Typed text whose connection dropped before the server confirmed it. It may or may not have arrived, so it is
    /// never sent again; show it instead. All text after it comes out too, until `takeInputAgain`: the rest of a line must
    /// not arrive without its start. So does text that still waits when the terminal ends.
    let uncertainInput: AsyncStream<String>

    private let client: RexClient
    private let stream: RexTerminalReader
    private let input: RexInputQueue
    private let pump = NIOLockedValueBox<Task<Void, Never>?>(nil)

    init(address: RexBlockAddress, client: RexClient, dialer: any RexDialer) {
        self.address = address
        self.client = client
        stream = RexTerminalReader(address: address, client: client, dialer: dialer)
        let uncertain: AsyncStream<String>.Continuation
        (uncertainInput, uncertain) = AsyncStream.makeStream()
        input = RexInputQueue(uncertain: uncertain)
    }

    /// The next event, or nil once the block closed, the client left or it was detached. Read in one task at a time; while
    /// nobody reads, the server holds the output back. Throws only `CancellationError`, which loses nothing.
    func next() async throws -> Event? {
        let event = try await stream.next()
        if event == nil { await detach() }
        return event
    }

    /// Types text, in the order of the calls. While the connection is down the text waits and is sent afterwards.
    func send(_ text: String) {
        input.append(text)
    }

    func takeInputAgain() { input.takeAgain() }

    func resize(_ size: RexSize) async {
        await client.resize(address, to: size)
    }

    /// Stops showing the terminal here. Its program and session go on.
    func detach() async {
        end()
        await client.release(address, of: self)
    }

    func start() {
        let input = input, client = client, address = address
        let task = Task {
            sending: while let text = await input.next() {
                do {
                    while true {
                        try await client.waitUntilOnline()
                        do {
                            _ = try await client.callBlock("write", address, ["data": .string(text)])
                            break
                        } catch RexError.offline {
                            // Nothing was sent; wait for the next connection.
                        }
                    }
                } catch {
                    input.giveBack(text)
                    switch error {
                    case RexError.interrupted, RexError.timedOut: continue
                    case RexError.server(_, _, let status) where status != 404: continue
                    default: break sending // The client or the block is gone.
                    }
                }
            }
            input.close()
        }
        pump.withLockedValue { $0 = task }
    }

    deinit { end() }

    func end() {
        input.finish()
        // The task hands over what it could not send.
        pump.withLockedValue { if let task = $0 { task.cancel() } else { input.close() } }
        Task { [stream] in await stream.stop() }
    }
}

/// Collects typed text, so what is typed during one request goes out together in the next.
private final class RexInputQueue: Sendable {
    /// Well below the smallest message limit of a server, even when every character is escaped.
    static let maxCharacters = 4096

    private struct State {
        var text = ""
        var givesBack = false
    }

    private let state = NIOLockedValueBox(State())
    private let uncertain: AsyncStream<String>.Continuation
    private let signal: AsyncStream<Void>
    private let wake: AsyncStream<Void>.Continuation

    init(uncertain: AsyncStream<String>.Continuation) {
        self.uncertain = uncertain
        (signal, wake) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    func append(_ more: String) {
        guard !more.isEmpty else { return }
        state.withLockedValue { state in
            if state.givesBack { uncertain.yield(more) } else { state.text += more }
        }
        wake.yield()
    }

    /// Hands back text that may not have arrived, with all that waits behind it and all that follows.
    func giveBack(_ lost: String) {
        state.withLockedValue { state in
            if !lost.isEmpty { uncertain.yield(lost) }
            if !state.text.isEmpty { uncertain.yield(state.text) }
            state = State(givesBack: true)
        }
    }

    func takeAgain() { state.withLockedValue { $0.givesBack = false } }

    /// Hands back what still waits; nothing is taken after it.
    func close() {
        giveBack("")
        uncertain.finish()
    }

    func finish() { wake.finish() }

    /// The next part at once, or nil when nothing waits.
    func take() -> String? {
        let part = state.withLockedValue { state in
            // By scalars: a single character can be made of any number of them.
            let part = String(state.text.unicodeScalars.prefix(Self.maxCharacters))
            state.text = String(state.text.unicodeScalars.dropFirst(Self.maxCharacters))
            return part
        }
        return part.isEmpty ? nil : part
    }

    /// Waits for the next part; nil once finished or cancelled.
    func next() async -> String? {
        while !Task.isCancelled {
            if let part = take() { return part }
            var signals = signal.makeAsyncIterator()
            guard await signals.next() != nil else { return nil }
        }
        return nil
    }
}

/// Reads a terminal's data stream and resumes it where it stopped.
private actor RexTerminalReader {
    private struct Resume {
        var token: Data
        var received: UInt64
    }

    private let address: RexBlockAddress
    private let client: RexClient
    private let dialer: any RexDialer
    private var socket: (any RexSocket)?
    private var parser: RexStreamParser?
    private var resume: Resume?
    private var events: [RexTerminal.Event] = []
    private var failures = 0
    /// The server ended the stream and wants a new one; do not ask in a tight loop.
    private var pausesFirst = false
    private var stopped = false
    private var isReading = false
    private var nextReaders: [CheckedContinuation<Void, Never>] = []

    init(address: RexBlockAddress, client: RexClient, dialer: any RexDialer) {
        self.address = address
        self.client = client
        self.dialer = dialer
    }

    func stop() {
        stopped = true
        socket?.send(.closed(code: 1000, reason: ""))
    }

    func next() async throws -> RexTerminal.Event? {
        // A new reader may start before a cancelled one is gone; both would open a stream.
        if isReading { await withCheckedContinuation { nextReaders.append($0) } }
        isReading = true
        defer {
            if nextReaders.isEmpty { isReading = false } else { nextReaders.removeFirst().resume() }
        }
        try Task.checkCancellation()
        while true {
            if !events.isEmpty { return events.removeFirst() }
            if stopped { return nil }
            if let socket {
                let message = try await socket.receive()
                if stopped { return nil }
                handle(message)
            } else {
                do {
                    if pausesFirst { try await Task.sleep(for: .milliseconds(250)) }
                    pausesFirst = false
                    try await open()
                    failures = 0
                } catch let error as CancellationError {
                    throw error
                } catch {
                    try await failed(error)
                }
            }
        }
    }

    private func handle(_ message: RexSocketMessage?) {
        switch message {
        case .binary(let data)?:
            resume?.received += UInt64(data.count)
            for item in parser?.feed(data) ?? [] {
                switch item {
                case .bytes(let bytes): events.append(.output(bytes))
                case .message(let message): if let event = RexTerminal.Event(message) { events.append(event) }
                }
            }
        case .text?: break
        case .closed(let code, let reason)?:
            socket = nil
            switch code {
            case 1000, 4000, 1008, 1011: stopped = true // ended, block closed, no such data, block failed
            case 1001 where reason == "keepalive timeout": break
            default: // a new stream with a new ticket
                resume = nil
                pausesFirst = true
            }
        case nil: socket = nil
        }
    }

    private func failed(_ error: any Error) async throws {
        if case RexError.server(_, _, let status) = error, status == 404 { stopped = true }
        failures += 1
        // The server keeps saying no. A dropped connection never ends the terminal.
        if failures >= 8, case RexError.unexpectedAnswer = error { stopped = true }
        if !stopped { try await Task.sleep(for: .milliseconds(100 << min(failures, 5))) }
    }

    /// Continues the stream after the last byte read, or starts a new one.
    private func open() async throws {
        do {
            try await client.waitUntilOnline()
        } catch RexError.offline {
            stopped = true
            return
        }
        let first: Data
        if let resume {
            first = RexHandshake.resume(token: resume.token, received: resume.received)
        } else {
            guard let hello = RexHandshake.hello(ticket: try await client.ticket(for: address)) else { throw RexError.unexpectedAnswer }
            first = hello
        }
        let socket = try await dialer.open(.terminalData)
        socket.send(.binary(first))
        var kept = false
        defer { if !kept { socket.send(.closed(code: 1000, reason: "")) } }
        guard case .binary(let data)? = try await socket.receive(), let answer = RexHandshake.answer(data) else {
            throw RexError.interrupted
        }
        switch answer {
        case .reject:
            resume = nil
            throw RexError.unexpectedAnswer
        case .welcome(let welcome):
            if stopped { return }
            if resume == nil {
                parser = RexStreamParser(nonce: welcome.nonce)
                events.append(.reset)
            }
            resume = Resume(token: welcome.token, received: resume?.received ?? 0)
            self.socket = socket
            kept = true
        }
    }
}

private extension RexTerminal.Event {
    /// Nil for a message this version does not know.
    init?(_ message: JSONValue) {
        switch message["type"]?.string {
        case "resize":
            guard let columns = message["cols"]?.int, let rows = message["rows"]?.int else { return nil }
            self = .resized(RexSize(columns: columns, rows: rows))
        case "theme":
            self = .theme(RexTheme(foreground: message["foreground"]?.string, background: message["background"]?.string,
                                   cursor: message["cursor"]?.string,
                                   palette: message["palette"]?.array?.compactMap(\.string) ?? [],
                                   scheme: message["scheme"]?.string))
        case "child_exited":
            self = .exited(code: message["exit_code"]?.int ?? -1)
        default: return nil
        }
    }
}
