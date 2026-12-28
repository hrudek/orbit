import Foundation
import NIOCore
import NIOSSH

/// Hands a channel's messages to one async reader. With `autoRead` off, the channel reads only while the reader waits,
/// so a slow reader slows the host down instead of filling the memory. All state stays on the channel's event loop.
final class ChannelInbox<Message: Sendable>: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = Message

    private final class Reader: @unchecked Sendable {
        var continuation: CheckedContinuation<Message?, any Error>?
        var cancelled = false
    }

    private let eventLoop: any EventLoop
    private var context: ChannelHandlerContext?
    private var messages = CircularBuffer<Message>()
    /// More than one only for a moment, when a new reader starts before a cancelled one is gone.
    private var readers = CircularBuffer<Reader>()
    private var end: Result<Message?, any Error>?

    init(eventLoop: any EventLoop) {
        self.eventLoop = eventLoop
    }

    /// The next message, or nil once the channel closed. A cancelled read loses nothing.
    func next() async throws -> Message? {
        let reader = Reader()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                eventLoop.execute {
                    reader.continuation = continuation
                    self.wait(reader)
                }
            }
        } onCancel: {
            eventLoop.execute {
                reader.cancelled = true
                guard let index = self.readers.firstIndex(where: { $0 === reader }) else { return }
                self.readers.remove(at: index)
                reader.continuation?.resume(throwing: CancellationError())
            }
        }
    }

    private func wait(_ reader: Reader) {
        if reader.cancelled {
            reader.continuation?.resume(throwing: CancellationError())
        } else if let message = messages.popFirst() {
            reader.continuation?.resume(returning: message)
        } else if let end {
            reader.continuation?.resume(with: end)
        } else {
            readers.append(reader)
            context?.read()
        }
    }

    private func finish(_ result: Result<Message?, any Error>) {
        guard end == nil else { return }
        end = result
        while let reader = readers.popFirst() { reader.continuation?.resume(with: result) }
    }

    func handlerAdded(context: ChannelHandlerContext) { self.context = context }

    func handlerRemoved(context: ChannelHandlerContext) {
        self.context = nil
        finish(.success(nil))
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        if let reader = readers.popFirst() {
            reader.continuation?.resume(returning: message)
        } else {
            messages.append(message)
        }
    }

    func channelReadComplete(context: ChannelHandlerContext) {
        if !readers.isEmpty { context.read() }
    }

    func channelInactive(context: ChannelHandlerContext) {
        finish(.success(nil))
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        finish(.failure(error))
        context.close(promise: nil)
    }
}

/// The client side of one SSH session channel: bytes in and out, replies to its requests, stderr and the exit status.
final class SSHSessionHandler: ChannelDuplexHandler {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    struct Outcome: Equatable, Sendable {
        var exitStatus: Int?
        var errors = ""
    }

    static let maxErrorBytes = 16 * 1024

    /// A terminal shows stderr with the output.
    private let mergesErrors: Bool
    private var replies = CircularBuffer<EventLoopPromise<Void>>()
    private var errorBytes: [UInt8] = []
    private var exitStatus: Int?

    init(mergesErrors: Bool = false) {
        self.mergesErrors = mergesErrors
    }

    var outcome: Outcome { Outcome(exitStatus: exitStatus, errors: String(decoding: errorBytes, as: UTF8.self)) }

    func expectReply(_ promise: EventLoopPromise<Void>) { replies.append(promise) }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard case .byteBuffer(let bytes) = message.data else { return }
        if message.type == .channel || mergesErrors {
            context.fireChannelRead(wrapInboundOut(bytes))
        } else if message.type == .stdErr {
            errorBytes += bytes.readableBytesView.prefix(Self.maxErrorBytes - errorBytes.count)
        }
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let bytes = unwrapOutboundIn(data)
        context.write(wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(bytes))), promise: promise)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent: replies.popFirst()?.succeed()
        case is ChannelFailureEvent: replies.popFirst()?.fail(SSHError.requestRefused)
        case let status as SSHChannelRequestEvent.ExitStatus: exitStatus = status.exitStatus
        default: context.fireUserInboundEventTriggered(event)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        while let reply = replies.popFirst() { reply.fail(SSHError.closed) }
        context.fireChannelInactive()
    }
}
