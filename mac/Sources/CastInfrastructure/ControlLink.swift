import CastProtocol
import Foundation
import Network

/// How a control connection ended when this side did not close it.
public enum ControlChannelDisconnect: Sendable, Equatable {
    /// The peer closed its side in order (FIN).
    case peerClosed
    /// The connection broke: reset by the peer, a network error, or a failed read.
    case failed
}

/// What the control channel reports, in order. `connected` or `connectFailed` comes first;
/// the stream ends after `connectFailed`, `disconnected`, or a local `close()`.
public enum ControlChannelEvent: Sendable, Equatable {
    case connected
    case connectFailed
    case received(ControlMessage)
    /// A frame broke docs/protocol.md §2.1. Nothing more is read after it; the channel stays
    /// writable so the session can send BYE protocol_error before closing.
    case malformed(ControlFrameError)
    case disconnected(ControlChannelDisconnect)
}

/// What the NWConnection shell must do next.
enum ControlLinkAction: Sendable, Equatable {
    case emit(ControlChannelEvent)
    /// Ask the connection for the next chunk.
    case receive
    case cancel
    /// Send FIN after the pending writes, then cancel. Never a read-side shutdown: on XNU,
    /// data arriving after shutdown(SHUT_RD) resets the connection.
    case closeGracefully
    case finish
}

/// The decisions behind NWControlChannel, free of Network callbacks and queues: framing through
/// ControlFrameDecoder and which connection state means what for the session.
struct ControlLink: Sendable {
    private enum Phase {
        case connecting
        case open
        /// A malformed frame was read: framing may be lost, so reading stopped.
        case deaf
        case ended
    }

    private var phase = Phase.connecting
    private var decoder = ControlFrameDecoder()

    mutating func stateChanged(_ state: NWConnection.State) -> [ControlLinkAction] {
        switch state {
        case .ready: return connected()
        case .waiting, .failed: return broke()
        case .cancelled: return ended([.finish])
        default: return []
        }
    }

    mutating func received(_ data: Data?, isComplete: Bool, error: NWError?) -> [ControlLinkAction] {
        guard phase == .open else { return [] }
        if error != nil { return ended([.emit(.disconnected(.failed)), .cancel]) }
        let delivered = deliver(data ?? Data())
        guard phase == .open else { return delivered }
        return delivered + (isComplete ? ended([.emit(.disconnected(.peerClosed)), .cancel]) : [.receive])
    }

    mutating func closeRequested() -> [ControlLinkAction] {
        switch phase {
        case .connecting: return ended([.cancel])
        case .open, .deaf: return ended([.closeGracefully])
        case .ended: return []
        }
    }

    private mutating func connected() -> [ControlLinkAction] {
        guard phase == .connecting else { return [] }
        phase = .open
        return [.emit(.connected), .receive]
    }

    private mutating func broke() -> [ControlLinkAction] {
        switch phase {
        case .connecting: return ended([.emit(.connectFailed), .cancel])
        case .open, .deaf: return ended([.emit(.disconnected(.failed)), .cancel])
        case .ended: return []
        }
    }

    /// Decoded frames up to and including the first malformed one.
    private mutating func deliver(_ data: Data) -> [ControlLinkAction] {
        var actions: [ControlLinkAction] = []
        for result in decoder.feed(data) {
            switch result {
            case .success(let message):
                actions.append(.emit(.received(message)))
            case .failure(let error):
                phase = .deaf
                return actions + [.emit(.malformed(error))]
            }
        }
        return actions
    }

    private mutating func ended(_ actions: [ControlLinkAction]) -> [ControlLinkAction] {
        phase = .ended
        return actions
    }
}
