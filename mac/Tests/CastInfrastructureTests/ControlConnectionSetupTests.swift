import CastDomain
import Foundation
import Network
import Testing
@testable import CastInfrastructure

@Suite struct ControlConnectionSetupTests {
    @Test func tcpNoDelayIsSet() throws {
        let tcp = try #require(ControlConnectionSetup.parameters().defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options)

        #expect(tcp.noDelay)
    }

    @Test func aSilentHostFailsTheConnectAttemptInBoundedTime() throws {
        let tcp = try #require(ControlConnectionSetup.parameters().defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options)

        #expect(tcp.connectionTimeout == 5)
    }

    @Test(arguments: [("10.0.0.7", UInt16(47800)), ("127.0.0.1", 1), ("tv.local", 65535)])
    func manualEntryConnectsToHostAndPort(host: String, port: UInt16) {
        let endpoint = ControlConnectionSetup.endpoint(for: .hostPort(host: host, port: port))

        #expect(endpoint == .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(integerLiteral: port)))
    }

    @Test func discoveredReceiverConnectsToItsTVCastService() {
        let endpoint = ControlConnectionSetup.endpoint(for: .service(name: "Living Room"))

        #expect(endpoint == .service(name: "Living Room", type: "_tvcast._tcp", domain: "local.", interface: nil))
    }
}
