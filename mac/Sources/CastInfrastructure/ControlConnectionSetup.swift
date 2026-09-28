import CastDomain
import Foundation
import Network

/// How a control connection is opened (docs/protocol.md §2).
enum ControlConnectionSetup {
    /// The session has no timer for `connecting`, so TCP itself gives up on a silent host.
    static let connectTimeoutSeconds = 5

    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = connectTimeoutSeconds
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = false
        return parameters
    }

    static func endpoint(for endpoint: Endpoint) -> NWEndpoint {
        switch endpoint {
        case .service(let name):
            return .service(name: name, type: BonjourDeviceBrowser.serviceType, domain: "local.", interface: nil)
        case .hostPort(let host, let port):
            return .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(integerLiteral: port))
        }
    }
}
