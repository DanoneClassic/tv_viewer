import CastDomain
import Network
import Testing
@testable import CastInfrastructure

@Suite struct PeerAddressNetworkTests {
    @Test(arguments: ["192.168.1.20", "127.0.0.1", "fe80::1%lo0"])
    func theAddressTextIsTheHostsOwnText(text: String) {
        let host = NWEndpoint.Host(text)

        #expect(PeerAddress(host).host == host.debugDescription)
    }

    /// The scope of a link-local IPv6 address must survive: the same NWEndpoint.Host goes back out.
    @Test func theNetworkHostIsTheOneTheAddressWasMadeFrom() {
        let host = NWEndpoint.Host("fe80::1%lo0")

        #expect(PeerAddress(host).networkHost == host)
    }

    @Test func anAddressMadeFromTextOnlyParsesItsText() {
        #expect(PeerAddress(host: "192.168.1.20").networkHost == NWEndpoint.Host("192.168.1.20"))
    }
}
