import Foundation
import NIOCore
import NIOPosix
import NIOSSH

/// An SSH server inside the test process: one user, no real shell.
final class SSHTestServer: Sendable {
    static let password = "correct horse"

    let port: Int
    private let channel: any Channel
    private let clients = ClientList()

    /// A shell echoes its input and prints its size; a command prints itself and exits with `exitStatus`.
    init(hostKey: NIOSSHPrivateKey, authorizedKey: String? = nil, answersKeepAlive: Bool = true,
         exitStatus: Int = 3) async throws {
        let clients = clients
        channel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                clients.add(channel)
                return channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(NIOSSHHandler(
                        role: .server(.init(hostKeys: [hostKey], userAuthDelegate: Login(authorizedKey: authorizedKey),
                                            globalRequestDelegate: answersKeepAlive ? nil : Silence())),
                        allocator: channel.allocator) { child, _ in
                            child.eventLoop.makeCompletedFuture {
                                try child.pipeline.syncOperations.addHandler(Session(exitStatus: exitStatus))
                            }
                        })
                }
            }
            .bind(host: "127.0.0.1", port: 0).get()
        port = channel.localAddress!.port!
    }

    func dropClients() { clients.closeAll() }

    func stop() async {
        dropClients()
        try? await channel.close().get()
    }

    private struct Login: NIOSSHServerUserAuthenticationDelegate {
        let authorizedKey: String?
        var supportedAuthenticationMethods: NIOSSHAvailableUserAuthenticationMethods { [.publicKey, .password] }

        func requestReceived(request: NIOSSHUserAuthenticationRequest,
                             responsePromise: EventLoopPromise<NIOSSHUserAuthenticationOutcome>) {
            let accepted = switch request.request {
            case .publicKey(let offer): authorizedKey?.hasPrefix(String(openSSHPublicKey: offer.publicKey)) == true
            case .password(let offer): offer.password == SSHTestServer.password
            default: false
            }
            responsePromise.succeed(accepted && request.username == "tester" ? .success : .failure)
        }
    }

    /// Never answers, like a host that is gone.
    private final class Silence: GlobalRequestDelegate {
        private var open: [EventLoopPromise<GlobalRequest.TCPForwardingResponse>] = []

        func tcpForwardingRequest(_ request: GlobalRequest.TCPForwardingRequest, handler: NIOSSHHandler,
                                  promise: EventLoopPromise<GlobalRequest.TCPForwardingResponse>) {
            open.append(promise)
        }

        deinit { for promise in open { promise.fail(ChannelError.ioOnClosedChannel) } }
    }

    private final class Session: ChannelInboundHandler {
        typealias InboundIn = SSHChannelData
        typealias OutboundOut = SSHChannelData

        private let exitStatus: Int

        init(exitStatus: Int) { self.exitStatus = exitStatus }

        private func send(_ text: String, type: SSHChannelData.DataType = .channel, _ context: ChannelHandlerContext) {
            context.writeAndFlush(wrapOutboundOut(.init(type: type, data: .byteBuffer(.init(string: text)))), promise: nil)
        }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            context.writeAndFlush(data, promise: nil)
        }

        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            switch event {
            case let request as SSHChannelRequestEvent.PseudoTerminalRequest:
                context.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
                send("size \(request.terminalCharacterWidth)x\(request.terminalRowHeight)\n", context)
            case is SSHChannelRequestEvent.ShellRequest:
                context.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
            case let request as SSHChannelRequestEvent.WindowChangeRequest:
                send("size \(request.terminalCharacterWidth)x\(request.terminalRowHeight)\n", context)
            case let request as SSHChannelRequestEvent.ExecRequest:
                context.triggerUserOutboundEvent(ChannelSuccessEvent(), promise: nil)
                send("ran \(request.command)", context)
                send("warning", type: .stdErr, context)
                context.triggerUserOutboundEvent(SSHChannelRequestEvent.ExitStatus(exitStatus: exitStatus), promise: nil)
                context.close(promise: nil)
            default: break
            }
        }
    }
}

/// Forwards one port to another and can cut every connection, like a phone that loses its network.
final class CutProxy: Sendable {
    let port: Int
    private let channel: any Channel
    private let clients = ClientList()

    init(to target: Int) async throws {
        let clients = clients
        channel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelOption(.autoRead, value: false)
            .childChannelInitializer { client in
                clients.add(client)
                return ClientBootstrap(group: client.eventLoop)
                    .channelInitializer { $0.pipeline.addHandler(Forward(to: client)) }
                    .connect(host: "127.0.0.1", port: target)
                    .flatMap { server in
                        clients.add(server)
                        return client.pipeline.addHandler(Forward(to: server)).flatMap { client.setOption(.autoRead, value: true) }
                    }
            }
            .bind(host: "127.0.0.1", port: 0).get()
        port = channel.localAddress!.port!
    }

    func cut() { clients.closeAll() }

    func stop() async {
        cut()
        try? await channel.close().get()
    }

    private final class Forward: ChannelInboundHandler, Sendable {
        typealias InboundIn = ByteBuffer
        private let target: any Channel

        init(to target: any Channel) { self.target = target }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) { target.writeAndFlush(unwrapInboundIn(data), promise: nil) }
        func channelInactive(context: ChannelHandlerContext) { target.close(promise: nil) }
    }
}

private final class ClientList: @unchecked Sendable {
    private let lock = NSLock()
    private var channels: [any Channel] = []

    func add(_ channel: any Channel) { lock.withLock { channels.append(channel) } }

    func closeAll() {
        let all = lock.withLock {
            defer { channels = [] }
            return channels
        }
        for channel in all { channel.close(promise: nil) }
    }
}
