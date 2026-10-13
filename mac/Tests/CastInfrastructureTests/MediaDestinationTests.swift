import CastDomain
import Testing
@testable import CastInfrastructure

@Suite struct MediaDestinationTests {
    /// The media goes to the address the control connection reached, at the port STREAM_STARTED named.
    @Test(arguments: [("192.168.1.20", 47801), ("127.0.0.1", 1), ("fe80::1%en0", 65535)])
    func mediaGoesToTheControlHostAtTheAnnouncedPort(host: String, mediaPort: Int) throws {
        let destination = try MediaDestination(host: PeerAddress(host: host), mediaPort: mediaPort)

        #expect(destination == MediaDestination(host: PeerAddress(host: host), port: UInt16(mediaPort)))
    }

    @Test(arguments: [0, -1, 65536])
    func aPortOutsideTheUDPRangeIsRefused(mediaPort: Int) {
        #expect(throws: MediaDestinationError.invalidMediaPort(mediaPort)) {
            try MediaDestination(host: PeerAddress(host: "192.168.1.20"), mediaPort: mediaPort)
        }
    }
}
