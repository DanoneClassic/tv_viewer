import CastDomain

public enum MediaDestinationError: Error, Equatable, Sendable {
    /// STREAM_STARTED named a port UDP cannot use.
    case invalidMediaPort(Int)
}

/// Where the UDP media goes: the host the control connection reached, at the port the receiver
/// announced in STREAM_STARTED (docs/protocol.md §2.2).
struct MediaDestination: Equatable, Sendable {
    let host: PeerAddress
    let port: UInt16

    init(host: PeerAddress, port: UInt16) {
        self.host = host
        self.port = port
    }

    init(host: PeerAddress, mediaPort: Int) throws {
        guard let port = UInt16(exactly: mediaPort), port > 0 else { throw MediaDestinationError.invalidMediaPort(mediaPort) }
        self.init(host: host, port: port)
    }
}
