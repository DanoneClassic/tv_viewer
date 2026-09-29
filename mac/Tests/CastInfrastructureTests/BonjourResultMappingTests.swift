import Foundation
import Network
import Testing
@testable import CastInfrastructure

@Suite struct BonjourResultMappingTests {
    @Test func serviceEndpointWithTXTBecomesANamedServiceWithItsRecord() {
        let endpoint = NWEndpoint.service(name: "Living Room", type: "_tvcast._tcp", domain: "local.", interface: nil)
        let metadata = NWBrowser.Result.Metadata.bonjour(NWTXTRecord(["v": "1", "id": "abc", "nm": "TV"]))

        let service = BonjourService(endpoint: endpoint, metadata: metadata)

        #expect(service == BonjourService(name: "Living Room", txt: ["v": "1", "id": "abc", "nm": "TV"]))
    }

    @Test func serviceWithoutMetadataHasAnEmptyRecord() {
        let endpoint = NWEndpoint.service(name: "TV", type: "_tvcast._tcp", domain: "local.", interface: nil)

        #expect(BonjourService(endpoint: endpoint, metadata: .none) == BonjourService(name: "TV", txt: [:]))
    }

    @Test func nonServiceEndpointsAreNotServices() {
        let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: 47800)

        #expect(BonjourService(endpoint: endpoint, metadata: .none) == nil)
    }

    @Test(arguments: [
        (NWBrowser.State.setup, BrowserReaction.none),
        (.ready, .none),
        (.waiting(.posix(.ENETDOWN)), .reset),
        (.failed(.posix(.ENETDOWN)), .resetAndFinish),
        (.cancelled, .finish),
    ])
    func browserStateChangesMapToDirectoryReactions(state: NWBrowser.State, expected: BrowserReaction) {
        #expect(BrowserReaction(state) == expected)
    }
}
