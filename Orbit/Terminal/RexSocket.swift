import Foundation
import NIOCore
import NIOHTTP1
import NIOSSH
import NIOWebSocket

enum RexSocketMessage: Equatable, Sendable {
    case text(String)
    case binary(Data)
    /// The other side closed the socket; nothing follows.
    case closed(code: Int, reason: String)
}

enum RexEndpoint: Sendable {
    case control, terminalData

    var path: String {
        switch self {
        case .control: "/api/control"
        case .terminalData: "/api/data"
        }
    }

    var subprotocol: String {
        switch self {
        case .control: "rex.control.v1"
        case .terminalData: "rex.data.terminal.v1"
        }
    }
}

/// One WebSocket to a Rex server.
protocol RexSocket: Sendable {
    /// Nil when the connection dropped without a close message.
    func receive() async throws -> RexSocketMessage?
    /// Does not wait. A message a dropped connection swallows shows only as that drop.
    func send(_ message: RexSocketMessage)
}

/// Opens sockets to one machine's Rex server.
protocol RexDialer: Sendable {
    func open(_ endpoint: RexEndpoint) async throws -> any RexSocket
    /// Whether the way to the server still works; a dead one is closed.
    func check() async -> Bool
}

/// The command that connects its input and output to the user's Rex server. It never starts, stops or changes one.
enum RexBridge {
    enum Tool: CaseIterable, Sendable { case rex, nc, python }

    /// Printed right before the bytes of the server, after anything the login scripts print.
    static let marker = "orbit-rex-bridge\n"
    static let notRunning = 69
    static let notInstalled = 127

    /// `rex __internal dial-stdio` is what Rex itself runs over SSH when a host refuses socket forwarding, and it knows
    /// where the socket is. The others serve a Rex without it. The script holds no single quote and no backslash, so
    /// every login shell passes it on unchanged.
    static func command(tools: [Tool] = Tool.allCases) -> String {
        let start = "echo " + marker.dropLast()
        var script = """
        PATH=$PATH:$HOME/.local/bin:/usr/local/bin:/opt/homebrew/bin
        s=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/rex/server.sock

        """
        if tools.contains(.rex) {
            script += """
            case $(rex __internal --help </dev/null 2>&1) in *dial-stdio*--autostart*)
            \(start)
            exec rex --autostart=false __internal dial-stdio;;
            esac

            """
        }
        script += """
        if [ ! -S "$s" ]; then
        if command -v rex >/dev/null 2>&1; then exit \(notRunning); fi
        exit \(notInstalled)
        fi

        """
        if tools.contains(.nc) {
            script += """
            case $(nc -h 2>&1) in *tUu*|*--unixsock*)
            \(start)
            exec nc -U "$s";;
            esac

            """
        }
        if tools.contains(.python) {
            script += """
            if command -v python3 >/dev/null 2>&1; then
            \(start)
            exec python3 -c "
            import os, select, socket, sys
            s = socket.socket(socket.AF_UNIX)
            s.connect(sys.argv[1])
            while True:
                for source in select.select([0, s], [], [])[0]:
                    data = os.read(0, 65536) if source == 0 else s.recv(65536)
                    if not data:
                        sys.exit()
                    if source == 0:
                        s.sendall(data)
                    else:
                        sys.stdout.buffer.write(data)
                        sys.stdout.buffer.flush()
            " "$s"
            fi

            """
        }
        return "exec sh -c '\(script)exit \(notInstalled)'"
    }
}

extension SSHConnection {
    /// One Rex socket over a command channel. OpenSSH allows ten channels per connection by default.
    func openRex(_ endpoint: RexEndpoint, tools: [RexBridge.Tool] = RexBridge.Tool.allCases,
                 timeout: Duration = .seconds(15)) async throws -> any RexSocket {
        let (channel, setup, handler) = try await openSession { channel in
            try RexSocketSetup(channel: channel)
        }
        let timer = channel.eventLoop.scheduleTask(in: TimeAmount(timeout)) {
            setup.upgraded.fail(SSHError.timedOut)
            channel.close(promise: nil)
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler {
            do {
                try await request(SSHChannelRequestEvent.ExecRequest(command: RexBridge.command(tools: tools), wantReply: true),
                                  on: channel, handler)
                setup.sendRequest(endpoint)
                try await setup.upgraded.futureResult.get()
            } catch RexError.notRunning {
                let outcome = try await channel.eventLoop.submit { handler.value.outcome }.get()
                if !isOpen { throw SSHError.closed }
                throw outcome.exitStatus == RexBridge.notInstalled ? RexError.notInstalled : RexError.notRunning
            } catch {
                channel.close(promise: nil)
                throw error
            }
            try await channel.setOption(.autoRead, value: false).get()
            return RexChannelSocket(channel: channel, inbox: setup.inbox)
        } onCancel: {
            channel.close(promise: nil)
        }
    }
}

/// The handlers that turn a bridge channel into a WebSocket.
private struct RexSocketSetup: Sendable {
    let channel: any Channel
    let upgraded: EventLoopPromise<Void>
    let inbox: ChannelInbox<RexSocketMessage>

    static let maxMessageBytes = 4 << 20

    init(channel: any Channel) throws {
        self.channel = channel
        let upgraded = channel.eventLoop.makePromise(of: Void.self)
        let inbox = ChannelInbox<RexSocketMessage>(eventLoop: channel.eventLoop)
        self.upgraded = upgraded
        self.inbox = inbox
        let upgrader = NIOWebSocketClientUpgrader(maxFrameSize: Self.maxMessageBytes) { channel, _ in
            channel.eventLoop.makeCompletedFuture {
                let pipeline = channel.pipeline.syncOperations
                try pipeline.addHandlers(
                    NIOWebSocketFrameAggregator(minNonFinalFragmentSize: 0, maxAccumulatedFrameCount: 1 << 16,
                                                maxAccumulatedFrameSize: Self.maxMessageBytes),
                    RexFrameHandler(), inbox)
                try pipeline.removeHandler(pipeline.handler(type: RexUpgradeWatcher.self), promise: nil)
                upgraded.succeed()
            }
        }
        let pipeline = channel.pipeline.syncOperations
        try pipeline.addHandler(BridgeStartHandler())
        try pipeline.addHTTPClientHandlers(withClientUpgrade: (upgraders: [upgrader], completionHandler: { _ in }))
        try pipeline.addHandler(RexUpgradeWatcher(upgraded: upgraded))
    }

    func sendRequest(_ endpoint: RexEndpoint) {
        let headers: HTTPHeaders = ["Host": "localhost", "Sec-WebSocket-Protocol": endpoint.subprotocol]
        let head = HTTPRequestHead(version: .http1_1, method: .GET, uri: endpoint.path, headers: headers)
        channel.write(HTTPClientRequestPart.head(head), promise: nil)
        channel.writeAndFlush(HTTPClientRequestPart.end(nil), promise: nil)
    }
}

/// Drops everything up to the bridge's marker, such as the greeting of a login script.
private final class BridgeStartHandler: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer

    static let maxNoise = 64 * 1024
    private var held = ByteBuffer()
    private var started = false

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard !started else { return context.fireChannelRead(data) }
        var bytes = unwrapInboundIn(data)
        held.writeBuffer(&bytes)
        if let range = Data(held.readableBytesView).range(of: Data(RexBridge.marker.utf8)) {
            started = true
            held.moveReaderIndex(forwardBy: range.upperBound)
            if held.readableBytes > 0 { context.fireChannelRead(wrapInboundOut(held)) }
            held = ByteBuffer()
        } else if held.readableBytes > Self.maxNoise {
            context.close(promise: nil)
        }
    }
}

/// Fails the upgrade when the server answers with something else or the bridge ends.
private final class RexUpgradeWatcher: ChannelInboundHandler, RemovableChannelHandler {
    typealias InboundIn = HTTPClientResponsePart

    private let upgraded: EventLoopPromise<Void>

    init(upgraded: EventLoopPromise<Void>) { self.upgraded = upgraded }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        if case .head(let head) = unwrapInboundIn(data) {
            upgraded.fail(RexError.refused(status: Int(head.status.code)))
            context.close(promise: nil)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        upgraded.fail(RexError.notRunning)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        // The bridge ended before the server answered: its exit status, which follows, says why.
        if !(error is HTTPParserError) { upgraded.fail(error) }
        context.close(promise: nil)
    }
}

/// Answers pings and turns whole frames into messages.
private final class RexFrameHandler: ChannelInboundHandler {
    typealias InboundIn = WebSocketFrame
    typealias InboundOut = RexSocketMessage
    typealias OutboundOut = WebSocketFrame

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let frame = unwrapInboundIn(data)
        var bytes = frame.unmaskedData
        switch frame.opcode {
        case .text: context.fireChannelRead(wrapInboundOut(.text(String(buffer: bytes))))
        case .binary: context.fireChannelRead(wrapInboundOut(.binary(Data(bytes.readableBytesView))))
        case .ping: context.writeAndFlush(wrapOutboundOut(.masked(.pong, bytes)), promise: nil)
        case .connectionClose:
            let code = bytes.readInteger(as: UInt16.self).map(Int.init) ?? 1005
            context.fireChannelRead(wrapInboundOut(.closed(code: code, reason: String(buffer: bytes))))
            context.writeAndFlush(wrapOutboundOut(.masked(.connectionClose, ByteBuffer(integer: UInt16(1000)))), promise: nil)
            context.close(promise: nil)
        default: break
        }
    }
}

private extension WebSocketFrame {
    static func masked(_ opcode: WebSocketOpcode, _ data: ByteBuffer) -> WebSocketFrame {
        WebSocketFrame(fin: true, opcode: opcode, maskKey: .random(), data: data)
    }
}

private struct RexChannelSocket: RexSocket {
    let channel: any Channel
    let inbox: ChannelInbox<RexSocketMessage>

    func receive() async throws -> RexSocketMessage? {
        do {
            return try await inbox.next()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
    }

    func send(_ message: RexSocketMessage) {
        switch message {
        case .text(let text): channel.writeAndFlush(WebSocketFrame.masked(.text, ByteBuffer(string: text)), promise: nil)
        case .binary(let data): channel.writeAndFlush(WebSocketFrame.masked(.binary, ByteBuffer(bytes: data)), promise: nil)
        case .closed(let code, let reason):
            var bytes = ByteBuffer(integer: UInt16(code))
            bytes.writeString(reason)
            let channel = channel
            channel.writeAndFlush(WebSocketFrame.masked(.connectionClose, bytes)).whenComplete { _ in
                // The server answers with its own close; do not wait for one that never comes.
                channel.eventLoop.scheduleTask(in: .seconds(2)) { channel.close(promise: nil) }
            }
        }
    }
}
