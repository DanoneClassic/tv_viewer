import CastDomain

public enum MediaDestinationError: Error, Equatable, Sendable {
    /// The receiver is only known by its Bonjour service name.
    case receiverNotResolved
    /// STREAM_STARTED named a port UDP cannot use.
    case invalidMediaPort(Int)
}

/// Where the UDP media goes: the host the control connection reached, at the port the receiver
/// announced in STREAM_STARTED (docs/protocol.md §2.2).
struct MediaDestination: Equatable, Sendable {
    let host: String
    let port: UInt16

    init(host: String, port: UInt16) {
        self.host = host
        self.port = port
    }

    init(receiver: Endpoint, mediaPort: Int) throws {
        guard case .hostPort(let host, _) = receiver else { throw MediaDestinationError.receiverNotResolved }
        guard let port = UInt16(exactly: mediaPort), port > 0 else { throw MediaDestinationError.invalidMediaPort(mediaPort) }
        self.init(host: host, port: port)
    }
}
