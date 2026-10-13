import CastDomain
import CastProtocol
import Foundation
import Network

public enum ControlChannelError: Error, Equatable, Sendable {
    /// The frame could not be handed to TCP: the connection is closed or broken.
    case sendFailed
}

/// The Mac's control connection to one receiver (docs/protocol.md §2): TCP with TCP_NODELAY,
/// frames encoded by ControlFrameCodec and decoded by ControlFrameDecoder. A thin shell over
/// NWConnection; ControlLink decides what every callback means.
/// Unchecked Sendable: `link` and `sink` are only touched on `queue`, where NWConnection calls back;
/// `peer` is written on `queue` and read from anywhere, under `peerLock`.
public final class NWControlChannel: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "dev.tvcast.control-channel")
    private var link = ControlLink()
    private var sink: AsyncStream<ControlChannelEvent>.Continuation?
    private let peerLock = NSLock()
    private var peer: PeerAddress?

    public init(endpoint: Endpoint) {
        connection = NWConnection(
            to: ControlConnectionSetup.endpoint(for: endpoint),
            using: ControlConnectionSetup.parameters()
        )
    }

    var transportOptions: NWProtocolOptions? {
        connection.parameters.defaultProtocolStack.transportProtocol
    }

    /// The address the connection reached (what a Bonjour service name resolved to), or nil until
    /// it is ready. Captured on `queue` when the connection becomes ready, before `connected` is
    /// emitted, and read from any thread under `peerLock`.
    public func resolvedPeer() -> PeerAddress? {
        peerLock.withLock { peer }
    }

    private func capturePeer(in state: NWConnection.State) {
        guard case .ready = state, case .hostPort(let host, _)? = connection.currentPath?.remoteEndpoint else { return }
        peerLock.withLock { peer = PeerAddress(host) }
    }

    /// Connects and reports what happens on the connection; call once.
    public func start() -> AsyncStream<ControlChannelEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ControlChannelEvent.self)
        continuation.onTermination = { [weak self] _ in self?.close() }
        queue.async { [self] in
            sink = continuation
            connection.stateUpdateHandler = { [self] state in
                capturePeer(in: state)
                perform(link.stateChanged(state))
            }
            connection.start(queue: queue)
        }
        return stream
    }

    public func send(_ message: ControlMessage) async throws {
        let frame = ControlFrameCodec.encode(message)
        try await withCheckedThrowingContinuation { (sent: CheckedContinuation<Void, Error>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                if error == nil { sent.resume() } else { sent.resume(throwing: ControlChannelError.sendFailed) }
            })
        }
    }

    /// Closes in order: frames already sent go out before FIN. The stream then ends without a
    /// `disconnected` event, because the session asked for it.
    public func close() {
        queue.async { [self] in perform(link.closeRequested()) }
    }

    private func perform(_ actions: [ControlLinkAction]) {
        actions.forEach(perform)
    }

    private func perform(_ action: ControlLinkAction) {
        switch action {
        case .emit(let event): sink?.yield(event)
        case .receive: receiveNext()
        case .cancel: connection.cancel()
        case .closeGracefully: sendFinThenCancel()
        case .finish: finish()
        }
    }

    private func receiveNext() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, isComplete, error in
            perform(link.received(data, isComplete: isComplete, error: error))
        }
    }

    private func sendFinThenCancel() {
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
    }

    /// Ends the stream and drops the handler, which holds `self`.
    private func finish() {
        sink?.finish()
        sink = nil
        connection.stateUpdateHandler = nil
    }
}
