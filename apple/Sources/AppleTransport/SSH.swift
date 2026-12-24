import CryptoKit
import Foundation
import NIOCore
import NIOPosix
import NIOSSH

typealias Emit = (String, Any?) -> Void

// All mutable SSH state lives on one NIO event loop. Flutter callbacks are
// dispatched by Transport on the main queue.
final class SSH: NIOSSHClientUserAuthenticationDelegate, NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private static let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    private let loop = group.next()
    private var offer: NIOSSHUserAuthenticationOffer?
    private var challenge: EventLoopPromise<Void>?
    private var verified: String?
    private var parent: Channel?
    private var child: Channel?
    private var stopped = false
    private var authenticated = false
    private var rejected = false
    private var timer: Scheduled<Void>?
    private let emit: Emit
    private let command: String
    private let cols: Int
    private let rows: Int

    init(user: String, pem: String?, password: String?, command: String,
         cols: Int, rows: Int, emit: @escaping Emit) throws {
        self.emit = emit
        self.command = command
        self.cols = cols
        self.rows = rows
        let method: NIOSSHUserAuthenticationOffer.Offer
        if let pem {
            method = try identity(pem).offer
        } else if let password {
            method = .password(.init(password: password))
        } else { throw TransportError.auth }
        offer = .init(username: user, serviceName: "", offer: method)
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise promise: EventLoopPromise<Void>) {
        let parts = String(openSSHPublicKey: hostKey).split(separator: " ")
        guard !stopped, challenge == nil, parts.count >= 2, let blob = Data(base64Encoded: String(parts[1]))
        else { promise.fail(TransportError.host); return }
        let fingerprint = "SHA256:" + Data(SHA256.hash(data: blob)).base64EncodedString().replacingOccurrences(of: "=", with: "")
        if let verified {
            if verified == fingerprint { promise.succeed(()) }
            else { promise.fail(TransportError.host); finish("host") }
            return
        }
        challenge = promise
        verified = fingerprint
        emit("verify", fingerprint)
    }

    func confirm(_ accepted: Bool) {
        loop.execute {
            guard let promise = self.challenge else { return }
            self.challenge = nil
            if accepted { promise.succeed(()) }
            else { self.finish("host"); promise.fail(TransportError.host) }
        }
    }

    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods,
                                nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        guard !stopped, challenge == nil, verified != nil, let offer else {
            // The server requested another method after our only offer.
            // Avoid closing the channel inside the NIO authentication callback.
            if !stopped && offer == nil {
                rejected = true
                loop.execute { self.finish("auth") }
            }
            nextChallengePromise.succeed(nil)
            return
        }
        self.offer = nil
        nextChallengePromise.succeed(offer)
    }

    func start(host: String, port: Int) {
        loop.execute {
            self.timer = self.loop.scheduleTask(in: .seconds(105)) { self.finish("timeout") }
            ClientBootstrap(group: self.loop).connectTimeout(.seconds(15)).channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    guard !self.stopped else { throw TransportError.invalid }
                    var config = SSHClientConfiguration(userAuthDelegate: self, serverAuthDelegate: self)
                    config.transportProtectionSchemes.append(CTRTransport.self)
                    let handler = NIOSSHHandler(role: .client(config),
                                                allocator: channel.allocator, inboundChildChannelInitializer: nil)
                    try channel.pipeline.syncOperations.addHandler(handler)
                    try channel.pipeline.syncOperations.addHandler(FailureHandler(session: self))
                }
            }.connect(host: host, port: port).whenComplete { result in
                do {
                    let channel = try result.get()
                    guard !self.stopped else { channel.close(promise: nil); return }
                    self.parent = channel
                    self.emit("tcp", nil)
                    channel.closeFuture.whenComplete { _ in self.finish("closed") }
                    let handler = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                    let promise = self.loop.makePromise(of: Channel.self)
                    handler.createChannel(promise) { child, type in
                        child.eventLoop.makeCompletedFuture {
                            guard !self.stopped, type == .session else { throw TransportError.invalid }
                            self.child = child
                            try child.pipeline.syncOperations.addHandler(TerminalHandler(session: self))
                        }
                    }
                    promise.futureResult.whenFailure { error in self.failed(error) }
                } catch { self.finish("connect") }
            }
        }
    }

    fileprivate func requestPTY(_ channel: Channel) {
        channel.triggerUserOutboundEvent(SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true, term: "xterm-256color", terminalCharacterWidth: cols, terminalRowHeight: rows,
            terminalPixelWidth: 0, terminalPixelHeight: 0, terminalModes: .init([:])))
            .whenFailure { _ in self.finish("pty") }
    }

    fileprivate func run(_ channel: Channel) {
        let event: Any = command.isEmpty
            ? SSHChannelRequestEvent.ShellRequest(wantReply: true)
            : SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true)
        channel.triggerUserOutboundEvent(event).whenFailure { _ in self.finish("exec") }
    }

    fileprivate func ready() {
        timer?.cancel()
        emit("ready", nil)
    }

    fileprivate func output(_ data: Data) { if !stopped { emit("data", data) } }

    func write(_ data: Data) {
        loop.execute {
            guard let child = self.child else { return }
            let packet = SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(bytes: data)))
            child.writeAndFlush(packet).whenFailure { _ in self.finish("write") }
        }
    }

    func resize(cols: Int, rows: Int) {
        loop.execute {
            self.child?.triggerUserOutboundEvent(SSHChannelRequestEvent.WindowChangeRequest(
                terminalCharacterWidth: cols, terminalRowHeight: rows, terminalPixelWidth: 0, terminalPixelHeight: 0),
                promise: nil)
        }
    }

    func close() { loop.execute { self.finish("closed") } }

    fileprivate func didAuthenticate() {
        authenticated = true
        emit("authenticated", nil)
    }

    fileprivate func failed(_ error: Error) {
        if let mismatch = error as? SSHNegotiationFailure {
            switch mismatch {
            case .hostKey: finish("hostAlgorithm")
            case .keyExchange: finish("keyExchange")
            case .cipher: finish("cipher")
            case .mac: finish("mac")
            @unknown default: finish("negotiation")
            }
        } else if let ssh = error as? NIOSSHError, ssh.type == .keyExchangeNegotiationFailure {
            finish("negotiation")
        } else {
            finish("ssh")
        }
    }

    fileprivate func finish(_ reason: String, status: Int? = nil) {
        guard !stopped else { return }
        stopped = true
        timer?.cancel()
        timer = nil
        challenge?.fail(TransportError.host)
        challenge = nil
        offer = nil
        child?.close(promise: nil)
        parent?.close(promise: nil)
        child = nil
        parent = nil
        let code: String
        if rejected { code = "auth" }
        else if reason == "closed" || reason == "ssh" {
            if verified == nil { code = "handshake" }
            else if !authenticated { code = "authClosed" }
            else { code = reason }
        } else { code = reason }
        emit("end", status as Any? ?? code)
    }
}

private final class FailureHandler: ChannelInboundHandler {
    typealias InboundIn = Any
    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent { session.didAuthenticate() }
        context.fireUserInboundEventTriggered(event)
    }
    let session: SSH
    init(session: SSH) { self.session = session }
    func errorCaught(context: ChannelHandlerContext, error: Error) { session.failed(error) }
}

private final class TerminalHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    let session: SSH
    var started = false
    var status: Int?
    init(session: SSH) { self.session = session }
    func channelActive(context: ChannelHandlerContext) { session.requestPTY(context.channel) }
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let packet = unwrapInboundIn(data)
        if packet.type == .channel, case .byteBuffer(let bytes) = packet.data {
            session.output(Data(bytes.readableBytesView))
        }
    }
    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent:
            if started { session.ready() }
            else { started = true; session.run(context.channel) }
        case is ChannelFailureEvent: session.finish(started ? "exec" : "pty")
        case let exit as SSHChannelRequestEvent.ExitStatus: status = exit.exitStatus
        default: context.fireUserInboundEventTriggered(event)
        }
    }
    func errorCaught(context: ChannelHandlerContext, error: Error) { session.failed(error) }
    func channelInactive(context: ChannelHandlerContext) { session.finish("closed", status: status) }
}
