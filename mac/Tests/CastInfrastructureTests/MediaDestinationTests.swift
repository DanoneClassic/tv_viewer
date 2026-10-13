import CastDomain
import Testing
@testable import CastInfrastructure

@Suite struct MediaDestinationTests {
    /// The media goes to the host the control connection reached, at the port STREAM_STARTED named.
    @Test(arguments: [("192.168.1.20", 47801), ("127.0.0.1", 1), ("tv.local", 65535)])
    func mediaGoesToTheControlHostAtTheAnnouncedPort(host: String, mediaPort: Int) throws {
        let destination = try MediaDestination(receiver: .hostPort(host: host, port: 47800), mediaPort: mediaPort)

        #expect(destination == MediaDestination(host: host, port: UInt16(mediaPort)))
    }

    @Test(arguments: [0, -1, 65536])
    func aPortOutsideTheUDPRangeIsRefused(mediaPort: Int) {
        #expect(throws: MediaDestinationError.invalidMediaPort(mediaPort)) {
            try MediaDestination(receiver: .hostPort(host: "192.168.1.20", port: 47800), mediaPort: mediaPort)
        }
    }

    /// A Bonjour service name says nothing about the host; it has to be resolved first.
    @Test func aServiceNameHasNoHostYet() {
        #expect(throws: MediaDestinationError.receiverNotResolved) {
            try MediaDestination(receiver: .service(name: "Living Room TV"), mediaPort: 47801)
        }
    }
}
