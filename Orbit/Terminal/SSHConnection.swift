import Foundation
import NIOConcurrencyHelpers
import NIOCore
import NIOPosix
import NIOSSH

enum SSHError: Error, Equatable, Sendable {
    /// No connection to the address, with the system's reason.
    case unreachable(String)
    case timedOut
    /// The host accepts neither this user nor this key or password.
    case loginRejected(allowsPassword: Bool)
    /// The user did not accept the host's key.
    case hostKeyRejected
    case hostKeyChanged(known: SSHHostKey, offered: SSHHostKey)
    /// The host refused a channel, command or terminal on a working connection.
    case requestRefused
    case closed

    /// Another attempt cannot succeed until the user changes something.
    var needsUser: Bool {
        switch self {
        case .loginRejected, .hostKeyRejected, .hostKeyChanged: true
        case .unreachable, .timedOut, .requestRefused, .closed: false
        }
    }
}

extension SSHError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .unreachable(let reason): "The machine can’t be reached: \(reason)"
        case .timedOut: "The machine did not answer in time."
        case .loginRejected: "The machine rejected the login."
        case .hostKeyRejected: "The machine’s key was not accepted."
        case .hostKeyChanged(_, let offered): "The machine’s key has changed (now \(offered.fingerprint)). Orbit did not connect."
        case .requestRefused: "The machine refused the request."
        case .closed: "The connection was closed."
        }
    }
}

/// One authenticated SSH connection that carries any number of shells and commands.
final class SSHConnection: Sendable {
    struct Options: Sendable {
        var connectTimeout: Duration = .seconds(10)
        /// For the handshake and login. The time the user takes to check a fingerprint does not count.
        var loginTimeout: Duration = .seconds(20)
        var keepAlive: Duration = .seconds(15)
    }

    typealias HostKeyConfirmation = @Sendable (SSHHostKey) async -> Bool

    private let channel: any Channel
    private let ssh: NIOLoopBound<NIOSSHHandler>
    private let session: NIOLoopBound<SSHSessionGuard>

    private init(channel: any Channel, ssh: NIOLoopBound<NIOSSHHandler>, session: NIOLoopBound<SSHSessionGuard>) {
        self.channel = channel
        self.ssh = ssh
        self.session = session
    }

    /// `confirm` is asked with the key of a host that `hostKeys` does not know. Its yes is stored; a changed key fails
    /// without asking. The task that asks is cancelled when the connection ends first.
    static func connect(to machine: TerminalMachine, credential: SSHCredential, hostKeys: SSHHostKeyStore,
                        options: Options = Options(), confirm: @escaping HostKeyConfirmation) async throws -> SSHConnection {
        // A name with several addresses can lead to several attempts; only the one that connects counts.
        let attempts = NIOLockedValueBox<[ObjectIdentifier: SSHConnection]>([:])
        let bootstrap = ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .connectTimeout(TimeAmount(options.connectTimeout))
            .channelOption(.socketOption(.so_keepalive), value: 1)
            .channelOption(.tcpOption(.tcp_nodelay), value: 1)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let session = SSHSessionGuard(machine: machine, credential: credential, hostKeys: hostKeys,
                                                  options: options, confirm: confirm, eventLoop: channel.eventLoop)
                    let ssh = NIOSSHHandler(
                        role: .client(.init(userAuthDelegate: session, serverAuthDelegate: session)),
                        allocator: channel.allocator, inboundChildChannelInitializer: nil)
                    session.ssh = ssh
                    let connection = SSHConnection(channel: channel, ssh: .init(ssh, eventLoop: channel.eventLoop),
                                                   session: .init(session, eventLoop: channel.eventLoop))
                    attempts.withLockedValue { $0[ObjectIdentifier(channel)] = connection }
                    try channel.pipeline.syncOperations.addHandlers(ssh, session)
                }
            }
        let attempt = bootstrap.connect(host: machine.address, port: machine.port)
        // Cancelling does not wait for the address lookup or the network.
        let connected = attempt.eventLoop.makePromise(of: (any Channel).self)
        attempt.cascade(to: connected)
        let channel: any Channel
        do {
            channel = try await withTaskCancellationHandler {
                try await connected.futureResult.get()
            } onCancel: {
                connected.fail(CancellationError())
                attempt.whenSuccess { $0.close(promise: nil) }
            }
        } catch {
            try Task.checkCancellation()
            throw connectFailure(error)
        }
        guard let connection = attempts.withLockedValue({ $0[ObjectIdentifier(channel)] }) else { throw SSHError.closed }
        do {
            return try await withTaskCancellationHandler {
                let session = connection.session
                try await channel.eventLoop.flatSubmit { session.value.ready.futureResult }.get()
                return connection
            } onCancel: {
                channel.close(promise: nil)
            }
        } catch {
            try Task.checkCancellation()
            throw (error as? SSHError) ?? .closed
        }
    }

    private static func connectFailure(_ error: any Error) -> SSHError {
        if case ChannelError.connectTimeout = error { return .timedOut }
        guard let error = error as? NIOConnectionError else { return .unreachable(String(describing: error)) }
        if let failure = error.connectionErrors.first?.error {
            if case ChannelError.connectTimeout = failure { return .timedOut }
            if let failure = failure as? IOError { return .unreachable(String(cString: strerror(failure.errnoCode))) }
        }
        return .unreachable(error.connectionErrors.isEmpty ? "unknown address" : "no connection")
    }

    var isOpen: Bool { channel.isActive }

    /// Whether the host still answers, for example after the app was in the background. Closes a dead connection.
    func check(within limit: Duration = .seconds(3)) async -> Bool {
        let session = session
        let answer = channel.eventLoop.flatSubmit { session.value.probe(within: TimeAmount(limit)) }
        return (try? await answer.get()) ?? false
    }

    func close() async {
        try? await channel.close().get()
    }

    // MARK: Shells and commands

    /// A login shell on a terminal of its own; it ends with the connection.
    func shell(columns: Int, rows: Int, term: String = "xterm-256color") async throws -> SSHShell {
        let (channel, inbox, handler) = try await openSession(mergesErrors: true) { channel in
            let inbox = ChannelInbox<ByteBuffer>(eventLoop: channel.eventLoop)
            try channel.pipeline.syncOperations.addHandler(inbox)
            return inbox
        }
        try await channel.setOption(.autoRead, value: false).get()
        try await request(SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true, term: term, terminalCharacterWidth: columns, terminalRowHeight: rows,
            terminalPixelWidth: 0, terminalPixelHeight: 0,
            terminalModes: SSHTerminalModes([.init(rawValue: 42): 1])), on: channel, handler) // IUTF8 (RFC 8160)
        try await request(SSHChannelRequestEvent.ShellRequest(wantReply: true), on: channel, handler)
        return SSHShell(channel: channel, inbox: inbox, handler: handler)
    }

    struct CommandResult: Equatable, Sendable {
        /// Nil when a signal ended the command.
        var exitStatus: Int?
        var output: Data
        var errors: String
    }

    /// Runs one command without input and returns the first `limit` bytes of its output.
    func run(_ command: String, limit: Int = 1 << 20) async throws -> CommandResult {
        let (channel, inbox, handler) = try await openSession { channel in
            let inbox = ChannelInbox<ByteBuffer>(eventLoop: channel.eventLoop)
            try channel.pipeline.syncOperations.addHandler(inbox)
            return inbox
        }
        return try await withTaskCancellationHandler {
            try await request(SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), on: channel, handler)
            channel.close(mode: .output, promise: nil)
            var output = Data()
            do {
                while output.count < limit, let bytes = try await inbox.next() {
                    output += bytes.readableBytesView.prefix(limit - output.count)
                }
            } catch let error as CancellationError {
                throw error
            } catch {
                throw SSHError.closed
            }
            if output.count >= limit { channel.close(promise: nil) }
            let outcome = try await channel.eventLoop.submit { handler.value.outcome }.get()
            if outcome.exitStatus == nil, !isOpen { throw SSHError.closed }
            return CommandResult(exitStatus: outcome.exitStatus, output: output, errors: outcome.errors)
        } onCancel: {
            channel.close(promise: nil)
        }
    }

    /// Opens a session channel; `setup` adds the handlers behind the SSH one on the event loop.
    func openSession<Setup: Sendable>(
        mergesErrors: Bool = false, setup: @escaping @Sendable (any Channel) throws -> Setup
    ) async throws -> (any Channel, Setup, NIOLoopBound<SSHSessionHandler>) {
        let ssh = ssh, eventLoop = channel.eventLoop
        let result = eventLoop.makePromise(of: (Setup, NIOLoopBound<SSHSessionHandler>).self)
        let opened = eventLoop.makePromise(of: (any Channel).self)
        opened.futureResult.whenFailure { result.fail($0) }
        eventLoop.execute {
            ssh.value.createChannel(opened) { channel, _ in
                channel.eventLoop.makeCompletedFuture {
                    let handler = SSHSessionHandler(mergesErrors: mergesErrors)
                    // The exit status comes after the end of the output.
                    try channel.syncOptions?.setOption(.allowRemoteHalfClosure, value: true)
                    try channel.pipeline.syncOperations.addHandler(handler)
                    let value = try setup(channel)
                    result.succeed((value, NIOLoopBound(handler, eventLoop: channel.eventLoop)))
                }
            }
        }
        do {
            let channel = try await opened.futureResult.get()
            let (value, handler) = try await result.futureResult.get()
            return (channel, value, handler)
        } catch {
            throw isOpen ? SSHError.requestRefused : SSHError.closed
        }
    }

    func request(_ event: any Sendable, on channel: any Channel, _ handler: NIOLoopBound<SSHSessionHandler>) async throws {
        try await channel.eventLoop.flatSubmit {
            let reply = channel.eventLoop.makePromise(of: Void.self)
            guard channel.isActive else {
                reply.fail(SSHError.closed)
                return reply.futureResult
            }
            handler.value.expectReply(reply)
            channel.triggerUserOutboundEvent(event, promise: nil)
            return reply.futureResult
        }.get()
    }
}

struct SSHShell: Sendable {
    fileprivate let channel: any Channel
    fileprivate let inbox: ChannelInbox<ByteBuffer>
    fileprivate let handler: NIOLoopBound<SSHSessionHandler>

    /// The next output, or nil once the shell ended or the connection dropped. The host waits while nobody reads.
    /// Throws only `CancellationError`, which loses nothing.
    func read() async throws -> Data? {
        do {
            return try await inbox.next().map { Data($0.readableBytesView) }
        } catch let error as CancellationError {
            throw error
        } catch {
            return nil
        }
    }

    func write(_ data: Data) async throws {
        do {
            try await channel.writeAndFlush(ByteBuffer(bytes: data)).get()
        } catch {
            throw SSHError.closed
        }
    }

    func resize(columns: Int, rows: Int) {
        channel.triggerUserOutboundEvent(SSHChannelRequestEvent.WindowChangeRequest(
            terminalCharacterWidth: columns, terminalRowHeight: rows, terminalPixelWidth: 0, terminalPixelHeight: 0),
            promise: nil)
    }

    /// Nil while the shell runs, and when a signal or a dropped connection ended it.
    var exitStatus: Int? {
        get async { try? await channel.eventLoop.submit { handler.value.outcome.exitStatus }.get() }
    }

    func close() async {
        try? await channel.close().get()
    }
}

/// Decides on the host key, logs in once, limits the time for both and then watches that the host still answers.
private final class SSHSessionGuard: ChannelInboundHandler {
    typealias InboundIn = Any

    let ready: EventLoopPromise<Void>
    weak var ssh: NIOSSHHandler?

    private let machine: TerminalMachine
    private let hostKeys: SSHHostKeyStore
    private let options: SSHConnection.Options
    private let confirm: SSHConnection.HostKeyConfirmation
    private let eventLoop: any EventLoop
    private var credential: SSHCredential?
    private var acceptedKey: SSHHostKey?
    private var context: ChannelHandlerContext?
    private var deadline: Scheduled<Void>?
    private var question: Task<Void, Never>?
    private var keepAlive: RepeatedTask?
    private var missedAnswers = 0
    private var finished = false

    init(machine: TerminalMachine, credential: SSHCredential, hostKeys: SSHHostKeyStore, options: SSHConnection.Options,
         confirm: @escaping SSHConnection.HostKeyConfirmation, eventLoop: any EventLoop) {
        self.machine = machine
        self.credential = credential
        self.hostKeys = hostKeys
        self.options = options
        self.confirm = confirm
        self.eventLoop = eventLoop
        ready = eventLoop.makePromise()
    }

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
        startDeadline()
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        self.context = nil
        end(.closed)
    }

    func channelInactive(context: ChannelHandlerContext) {
        end(.closed)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        end((error as? SSHError) ?? .closed)
        context.close(promise: nil)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent {
            finished = true
            deadline?.cancel()
            ready.succeed()
            startKeepAlive()
        }
        context.fireUserInboundEventTriggered(event)
    }

    /// The first reason wins: closing the channel causes more errors.
    private func end(_ error: SSHError) {
        deadline?.cancel()
        keepAlive?.cancel()
        question?.cancel()
        guard !finished else { return }
        finished = true
        ready.fail(error)
    }

    private func stop(_ error: SSHError) {
        end(error)
        context?.close(promise: nil)
    }

    private func startDeadline() {
        deadline?.cancel()
        guard !finished else { return }
        deadline = eventLoop.assumeIsolated().scheduleTask(in: TimeAmount(options.loginTimeout)) { self.stop(.timedOut) }
    }

    // MARK: Keepalive

    private func startKeepAlive() {
        let interval = TimeAmount(options.keepAlive)
        let bound = NIOLoopBound(self, eventLoop: eventLoop)
        keepAlive = eventLoop.scheduleRepeatedTask(initialDelay: interval, delay: interval) { _ in
            let guardian = bound.value
            // Two in a row: after the app was suspended, the first tick finds an answer that is merely late.
            if guardian.missedAnswers >= 2 {
                guardian.context?.close(promise: nil)
            } else {
                guardian.missedAnswers += 1
                guardian.ask().whenComplete { _ in }
            }
        }
    }

    /// Takes back a port forwarding that never existed: the host changes nothing but must answer. The library offers no
    /// other request of this kind.
    private func ask() -> EventLoopFuture<Bool> {
        let reply = eventLoop.makePromise(of: GlobalRequest.TCPForwardingResponse?.self)
        guard let ssh, let context, context.channel.isActive else {
            reply.fail(SSHError.closed)
            return eventLoop.makeSucceededFuture(false)
        }
        ssh.sendTCPForwardingRequest(.cancel(host: "localhost", port: 0), promise: reply)
        let bound = NIOLoopBound(self, eventLoop: eventLoop)
        return reply.futureResult.map { _ in }.flatMapError { [eventLoop] error in
            (error as? NIOSSHError)?.type == .globalRequestRefused
                ? eventLoop.makeSucceededVoidFuture() : eventLoop.makeFailedFuture(error)
        }.map {
            bound.value.missedAnswers = 0
            return true
        }.recover { _ in false }
    }

    func probe(within limit: TimeAmount) -> EventLoopFuture<Bool> {
        let result = eventLoop.makePromise(of: Bool.self)
        let bound = NIOLoopBound(self, eventLoop: eventLoop)
        let timer = eventLoop.scheduleTask(in: limit) {
            result.succeed(false)
            bound.value.context?.close(promise: nil)
        }
        ask().whenSuccess { alive in
            timer.cancel()
            result.succeed(alive)
        }
        return result.futureResult
    }
}

extension SSHSessionGuard: NIOSSHClientServerAuthenticationDelegate {
    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let offered = SSHHostKey(hostKey)
        // The host proves its key again when it renews the session keys.
        if let acceptedKey {
            if acceptedKey == offered {
                validationCompletePromise.succeed()
            } else {
                refuse(.hostKeyChanged(known: acceptedKey, offered: offered), validationCompletePromise)
            }
            return
        }
        switch hostKeys.check(offered, address: machine.address, port: machine.port) {
        case .trusted:
            acceptedKey = offered
            validationCompletePromise.succeed()
        case .changed(let known):
            refuse(.hostKeyChanged(known: known, offered: offered), validationCompletePromise)
        case .unknown:
            deadline?.cancel()
            let bound = NIOLoopBound(self, eventLoop: eventLoop)
            let eventLoop = eventLoop, confirm = confirm
            question = Task {
                let accepted = await confirm(offered)
                eventLoop.execute { bound.value.confirmed(offered, accepted, validationCompletePromise) }
            }
        }
    }

    private func confirmed(_ key: SSHHostKey, _ accepted: Bool, _ promise: EventLoopPromise<Void>) {
        question = nil
        // The connection ended while the question was open.
        guard !finished else { return promise.fail(SSHError.closed) }
        guard accepted else { return refuse(.hostKeyRejected, promise) }
        // Another connection may have stored a key meanwhile.
        if case .changed(let known) = hostKeys.trust(key, address: machine.address, port: machine.port) {
            return refuse(.hostKeyChanged(known: known, offered: key), promise)
        }
        acceptedKey = key
        startDeadline()
        promise.succeed()
    }

    private func refuse(_ error: SSHError, _ promise: EventLoopPromise<Void>) {
        end(error)
        promise.fail(error)
        context?.close(promise: nil)
    }
}

extension SSHSessionGuard: NIOSSHClientUserAuthenticationDelegate {
    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods,
                                nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        let offer: NIOSSHUserAuthenticationOffer.Offer? = switch credential {
        case .key(let identity) where availableMethods.contains(.publicKey):
            .privateKey(.init(privateKey: NIOSSHPrivateKey(ed25519Key: identity.key)))
        case .password(let password) where availableMethods.contains(.password):
            .password(.init(password: password))
        default: nil
        }
        credential = nil
        if let offer {
            nextChallengePromise.succeed(.init(username: machine.user, serviceName: "", offer: offer))
        } else {
            nextChallengePromise.succeed(nil)
            stop(.loginRejected(allowsPassword: availableMethods.contains(.password)))
        }
    }
}
