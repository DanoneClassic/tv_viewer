import Foundation
import Testing
import TestSupport
@testable import CastProtocol

@Suite struct MediaPacketTests {
    static let vectors = try! GoldenVectors.load("media_header")
    static let validCases = vectors.filter { $0.expected["decoded"] != nil }
    static let errorCases = vectors.filter { $0.expected["error"] != nil }

    @Test(arguments: validCases)
    func decodesValidPacketsPerVector(_ vector: GoldenCase) throws {
        let bytes = try vector.input.hexData("hex")
        let packet = try MediaPacket.decode(bytes)
        let decoded = vector.expected["decoded"]!

        #expect(packet.header.stream.rawValue == UInt8(try decoded.int("strm")))
        #expect(packet.header.sequence == UInt16(try decoded.int("sequence")))
        #expect(packet.header.frameId == UInt32(try decoded.int("frameId")))
        #expect(packet.header.timestamp == UInt32(try decoded.int("timestamp")))
        #expect(packet.header.fragmentIndex == UInt16(try decoded.int("fragmentIndex")))
        #expect(packet.header.fragmentCount == UInt16(try decoded.int("fragmentCount")))
        #expect(packet.header.keyframe == (try decoded.bool("keyframe")))
        #expect(packet.header.codecConfig == (try decoded.bool("codecConfig")))
        #expect(packet.payload == (try decoded.hexData("payload")))
    }

    @Test(arguments: errorCases)
    func rejectsInvalidPacketsPerVector(_ vector: GoldenCase) throws {
        let bytes = try vector.input.hexData("hex")
        let expectedCode = try vector.expected.string("error")

        #expect(throws: expectedError(for: expectedCode)) {
            try MediaPacket.decode(bytes)
        }
    }

    @Test
    func encodeRoundTripsThroughDecode() throws {
        let header = MediaPacketHeader(
            stream: .audio,
            keyframe: true,
            codecConfig: true,
            sequence: 42,
            frameId: 7,
            timestamp: 900,
            fragmentIndex: 1,
            fragmentCount: 3
        )
        let packet = MediaPacket(header: header, payload: Data([0xDE, 0xAD, 0xBE, 0xEF]))

        let decoded = try MediaPacket.decode(packet.encode())

        #expect(decoded == packet)
    }

    @Test
    func decodesFromANonZeroStartIndexSlice() throws {
        // Prepend a byte of junk, then decode the slice that starts after
        // it. `Data` slices keep their original indices, so a decoder that
        // assumes index 0 would misread the header.
        let bytes = try Self.validCases[0].input.hexData("hex")
        var buffer = Data([0xFF])
        buffer.append(bytes)
        let slice = buffer[buffer.index(after: buffer.startIndex)...]

        let decoded = try MediaPacket.decode(slice)

        #expect(decoded == (try MediaPacket.decode(bytes)))
    }

    @Test
    func reservedFlagBitsAreIgnoredOnDecodeAndNeverReEmitted() throws {
        // vector "reserved flag bits set are ignored, keyframe still exposed"
        let bytes = try #require(Self.vectors.first { $0.name.contains("reserved flag bits set are ignored") }).input.hexData("hex")

        let decoded = try MediaPacket.decode(bytes)
        let reEncoded = decoded.encode()

        #expect(decoded.header.keyframe == true)
        #expect(decoded.header.codecConfig == false)
        // Byte 1 of the re-encoded header (the flags byte) must carry only
        // the known bits (0x01), never the raw 0xFD read from the wire.
        #expect(reEncoded[reEncoded.index(reEncoded.startIndex, offsetBy: 1)] == 0x01)
    }

    private func expectedError(for code: String) -> MediaPacketError {
        switch code {
        case "truncated": return .truncated
        case "bad_version": return .badVersion
        case "bad_stream": return .badStream
        case "bad_fragment": return .badFragment
        default: fatalError("unknown vector error code \(code)")
        }
    }
}
