import CastDomain
import Testing

@Suite struct MediaHostSelectionTests {
    private let manual = Endpoint.hostPort(host: "tv.local", port: 47800)
    private let discovered = Endpoint.service(name: "Living Room TV")

    /// The address the control connection really reached beats anything typed or advertised.
    @Test func theResolvedPeerIsPreferredOverAManualHost() throws {
        let peer = PeerAddress(host: "192.168.1.20")

        #expect(try MediaHostSelection.choose(resolved: peer, endpoint: manual) == peer)
    }

    /// A discovered TV has only a service name; its address is the connection's resolved peer.
    @Test func aDiscoveredTvIsReachedThroughItsResolvedPeer() throws {
        let peer = PeerAddress(host: "fe80::1%en0")

        #expect(try MediaHostSelection.choose(resolved: peer, endpoint: discovered) == peer)
    }

    @Test func aManualHostIsTheFallbackWhileThePeerIsUnknown() throws {
        #expect(try MediaHostSelection.choose(resolved: nil, endpoint: manual) == PeerAddress(host: "tv.local"))
    }

    @Test func aServiceNameWithoutAResolvedPeerHasNoHost() {
        #expect(throws: MediaHostError.receiverNotResolved) {
            try MediaHostSelection.choose(resolved: nil, endpoint: discovered)
        }
    }
}
