import CastDomain
import CastProtocol
import Foundation
import Testing
@testable import CastInfrastructure

private func audio(frames: Int, atUs time: Int64 = 0, value: Float = 0.5) -> CapturedAudio {
    CapturedAudio(
        channels: [[Float](repeating: value, count: frames), [Float](repeating: -value, count: frames)],
        presentationTimeUs: time)
}

@Suite struct PCMAudioPacketizerTests {
    @Test func aCapturedBufferBecomesAnAudioDatagramWithS16LEPayload() throws {
        var packetizer = PCMAudioPacketizer()

        let datagrams = try packetizer.datagrams(for: audio(frames: 240))

        let packet = try MediaPacket.decode(try #require(datagrams.first))
        #expect(datagrams.count == 1)
        #expect(packet.header.stream == .audio)
        #expect(packet.payload.count == 960)
        // 0.5 is 16384 = 0x4000 and -0.5 is 0xC000, little-endian, left channel first.
        #expect(packet.payload.prefix(4) == Data([0x00, 0x40, 0x00, 0xC0]))
    }

    @Test func theCountersRunAcrossBuffers() throws {
        var packetizer = PCMAudioPacketizer()

        _ = try packetizer.datagrams(for: audio(frames: 100))
        let datagrams = try packetizer.datagrams(for: audio(frames: 380, atUs: 2_083))

        let headers = try datagrams.map { try MediaPacket.decode($0).header }
        #expect(headers.map(\.sequence) == [0, 1])
        #expect(headers.map(\.timestamp) == [0, 240])
    }
}
