import Foundation
import Testing
@testable import CastProtocol

private let startCode: [UInt8] = [0, 0, 0, 1]
private let sps = Data([0x67, 0x42, 0xC0, 0x1F])
private let pps = Data([0x68, 0xCE, 0x3C, 0x80])

/// One AVCC NAL of `size` bytes (4-byte length prefix), starting with the NAL header `type`.
private func avcc(nalType: UInt8, size: Int) -> Data {
    var data = Data([UInt8(size >> 24 & 0xFF), UInt8(size >> 16 & 0xFF), UInt8(size >> 8 & 0xFF), UInt8(size & 0xFF)])
    data.append(nalType)
    data.append(Data((1..<size).map { UInt8(truncatingIfNeeded: $0) }))
    return data
}

private func unit(
    _ data: Data, keyframe: Bool = false, parameterSets: [Data] = [], timeUs: Int64 = 0
) -> VideoAccessUnit {
    VideoAccessUnit(avcc: data, nalLengthSize: 4, isKeyframe: keyframe, parameterSets: parameterSets, presentationTimeUs: timeUs)
}

private func decode(_ datagrams: [Data]) throws -> [MediaPacket] {
    try datagrams.map { try MediaPacket.decode($0) }
}

@Suite struct VideoAccessUnitPacketizerTests {
    @Test func aPFrameGoesOutAsAnnexBWithoutFlags() throws {
        var packetizer = VideoAccessUnitPacketizer()

        let packets = try decode(try packetizer.datagrams(for: unit(avcc(nalType: 0x41, size: 3))))

        #expect(packets.count == 1)
        #expect(Array(packets[0].payload) == startCode + [0x41, 1, 2])
        #expect(packets[0].header.stream == .video)
        #expect(packets[0].header.keyframe == false)
        #expect(packets[0].header.codecConfig == false)
    }

    /// docs/protocol.md §3.2: SPS and PPS precede the IDR, and every fragment of that frame is
    /// flagged KEYFRAME|CODEC_CONFIG.
    @Test func aKeyframeCarriesSPSAndPPSAndFlagsEveryFragment() throws {
        var packetizer = VideoAccessUnitPacketizer()
        let idr = avcc(nalType: 0x65, size: 3000)

        let packets = try decode(try packetizer.datagrams(for: unit(idr, keyframe: true, parameterSets: [sps, pps])))

        let payload = packets.reduce(Data()) { $0 + $1.payload }
        #expect(Array(payload.prefix(16)) == startCode + Array(sps) + startCode + Array(pps))
        #expect(packets.count == 3)
        #expect(packets.allSatisfy { $0.header.keyframe && $0.header.codecConfig })
    }

    /// A keyframe whose parameter sets are missing must not claim CODEC_CONFIG.
    @Test func aKeyframeWithoutParameterSetsIsNotFlaggedAsCodecConfig() throws {
        var packetizer = VideoAccessUnitPacketizer()

        let packets = try decode(try packetizer.datagrams(for: unit(avcc(nalType: 0x65, size: 3), keyframe: true)))

        #expect(packets.allSatisfy { $0.header.keyframe && !$0.header.codecConfig })
    }

    @Test(arguments: [1, 1180, 1181, 5000, 100_000])
    func everyDatagramFitsTheTwelveHundredByteLimit(nalSize: Int) throws {
        var packetizer = VideoAccessUnitPacketizer()

        let datagrams = try packetizer.datagrams(for: unit(avcc(nalType: 0x41, size: nalSize)))

        #expect(datagrams.allSatisfy { $0.count <= 1200 })
        #expect(datagrams.dropLast().allSatisfy { $0.count == 1200 })
    }

    @Test func fragmentsReassembleToTheAnnexBAccessUnit() throws {
        var packetizer = VideoAccessUnitPacketizer()
        let source = avcc(nalType: 0x65, size: 4000)

        let packets = try decode(try packetizer.datagrams(for: unit(source, keyframe: true, parameterSets: [sps, pps])))

        let expected = try AnnexB.convert(avcc: source, nalLengthSize: 4, parameterSets: [sps, pps])
        #expect(packets.reduce(Data()) { $0 + $1.payload } == expected)
        #expect(packets.map(\.header.fragmentIndex) == Array(0..<UInt16(packets.count)))
    }

    @Test func sequenceAndFrameIdContinueAcrossFrames() throws {
        var packetizer = VideoAccessUnitPacketizer()

        let first = try decode(try packetizer.datagrams(for: unit(avcc(nalType: 0x41, size: 2000))))
        let second = try decode(try packetizer.datagrams(for: unit(avcc(nalType: 0x41, size: 10))))

        #expect((first + second).map(\.header.sequence) == [0, 1, 2])
        #expect((first + second).map(\.header.frameId) == [0, 0, 1])
    }

    /// docs/protocol.md §3.1: video timestamps tick at 90 kHz.
    @Test(arguments: [
        (Int64(0), UInt32(0)),
        (1_000_000, 90_000),
        (16_667, 1_500),
        (11, 0),
        (47_721_858_845, 0), // 2³² ticks after zero: the field wraps
        (47_721_858_856, 1),
    ])
    func timestampIsThePresentationTimeAtNinetyKilohertz(timeUs: Int64, ticks: UInt32) throws {
        var packetizer = VideoAccessUnitPacketizer()

        let packets = try decode(try packetizer.datagrams(for: unit(avcc(nalType: 0x41, size: 3), timeUs: timeUs)))

        #expect(packets.map(\.header.timestamp) == [ticks])
    }

    /// docs/protocol.md §3.1: an empty frame produces no packets.
    @Test func anEmptyAccessUnitSendsNothing() throws {
        var packetizer = VideoAccessUnitPacketizer()

        #expect(try packetizer.datagrams(for: unit(Data())).isEmpty)
        #expect(try decode(try packetizer.datagrams(for: unit(avcc(nalType: 0x41, size: 3)))).map(\.header.frameId) == [0])
    }

    @Test func aTruncatedAccessUnitIsRejected() {
        var packetizer = VideoAccessUnitPacketizer()

        #expect(throws: AnnexB.Error.truncated) {
            try packetizer.datagrams(for: unit(Data([0, 0, 0, 9, 0x41])))
        }
    }
}
