import CastDomain
import CastProtocol
import Foundation
import Testing
@testable import CastInfrastructure

private let sps = Data([0x67, 0x42, 0xC0, 0x1F])
private let pps = Data([0x68, 0xCE, 0x3C, 0x80])

private func encoded(_ avcc: Data, keyframe: Bool, timeUs: Int64 = 0) -> EncodedFrame {
    EncodedFrame(
        data: avcc, nalLengthSize: 4, isKeyframe: keyframe, parameterSets: keyframe ? [sps, pps] : [],
        presentationTimeUs: timeUs)
}

@Suite struct H264VideoPacketizerTests {
    @Test func anEncodedKeyframeBecomesAnnexBDatagramsFlaggedAsKeyframeAndCodecConfig() throws {
        var packetizer = H264VideoPacketizer()
        let idr = Data([0, 0, 0, 2, 0x65, 0x88])

        let packets = try packetizer.datagrams(for: encoded(idr, keyframe: true, timeUs: 1_000_000)).map(MediaPacket.decode)

        let startCode = Data([0, 0, 0, 1])
        let annexB: Data = startCode + sps + startCode + pps + startCode + Data([0x65, 0x88])
        #expect(packets.count == 1)
        #expect(packets[0].payload == annexB)
        #expect(packets[0].header.keyframe && packets[0].header.codecConfig)
        #expect(packets[0].header.timestamp == 90_000)
    }

    @Test func framesOfOneStreamShareItsCounters() throws {
        var packetizer = H264VideoPacketizer()
        let slice = Data([0, 0, 0, 2, 0x41, 0x9A])

        let first = try packetizer.datagrams(for: encoded(slice, keyframe: false)).map(MediaPacket.decode)
        let second = try packetizer.datagrams(for: encoded(slice, keyframe: false)).map(MediaPacket.decode)

        #expect((first + second).map(\.header.frameId) == [0, 1])
        #expect((first + second).map(\.header.sequence) == [0, 1])
        #expect(second.allSatisfy { !$0.header.keyframe && !$0.header.codecConfig })
    }
}
