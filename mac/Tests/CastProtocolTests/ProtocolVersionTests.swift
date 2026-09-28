import Foundation
import Testing
@testable import CastProtocol

/// docs/protocol.md: one version number, used in HELLO/HELLO_ACK `protocolVersion` and the media header `ver`.
@Suite struct ProtocolVersionTests {
    @Test func theProtocolVersionIsOne() {
        #expect(ProtocolVersion.current == 1)
    }

    @Test func theMediaHeaderCarriesTheProtocolVersion() {
        let header = MediaPacketHeader(stream: .audio, sequence: 0, frameId: 0, timestamp: 0, fragmentIndex: 0, fragmentCount: 1)

        let firstByte = MediaPacket(header: header, payload: Data()).encode()[0]

        #expect(Int(firstByte >> 4) == ProtocolVersion.current)
    }
}
