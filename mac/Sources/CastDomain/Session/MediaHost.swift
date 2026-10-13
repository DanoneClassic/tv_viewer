import Foundation

/// The address a control connection really reached. `host` is its text (an IPv6 link-local one
/// keeps its `%interface` scope); `native` is the adapter's own address value, carried through
/// untouched so the media socket can be opened to exactly that address without re-parsing text.
/// The domain never looks inside `native`. Equality is by `host` alone.
public struct PeerAddress: Sendable, Equatable {
    public let host: String
    public let native: (any Sendable)?

    public init(host: String, native: (any Sendable)? = nil) {
        self.host = host
        self.native = native
    }

    /// `native` is deliberately not compared: it is an opaque adapter value that need not be
    /// Equatable, and two addresses with the same text are the same address for the session.
    public static func == (lhs: PeerAddress, rhs: PeerAddress) -> Bool {
        lhs.host == rhs.host
    }
}

public enum MediaHostError: Error, Equatable, Sendable {
    /// The receiver is only known by its Bonjour service name and no connection has resolved it.
    case receiverNotResolved
}

/// Which host the UDP media goes to.
public enum MediaHostSelection {
    /// The peer the control connection resolved wins: for a Bonjour TV it is the only address
    /// there is, and for a manual one it is the address actually reached, so the media follows the
    /// control connection even when the typed name resolves to several. With no peer, a manual
    /// endpoint's own host is used; a bare service name cannot be streamed to.
    ///
    /// When a service resolves to both IPv4 and IPv6, the connection already settled on one
    /// (Network.framework's connection racing); that one is used, with no preference here, so
    /// media and control always travel the same path.
    public static func choose(resolved: PeerAddress?, endpoint: Endpoint) throws -> PeerAddress {
        if let resolved { return resolved }
        guard case .hostPort(let host, _) = endpoint else { throw MediaHostError.receiverNotResolved }
        return PeerAddress(host: host)
    }
}
