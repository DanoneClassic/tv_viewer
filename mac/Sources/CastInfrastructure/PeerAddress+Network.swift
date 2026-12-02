import CastDomain
import Network

extension PeerAddress {
    /// Keeps the NWEndpoint.Host itself: an IPv6 link-local address carries its interface scope
    /// inside the value, and text would lose it on the way back.
    init(_ host: NWEndpoint.Host) {
        self.init(host: host.debugDescription, native: host)
    }

    /// The host to open sockets to: the original value if there is one, else the parsed text.
    var networkHost: NWEndpoint.Host {
        (native as? NWEndpoint.Host) ?? NWEndpoint.Host(host)
    }
}
