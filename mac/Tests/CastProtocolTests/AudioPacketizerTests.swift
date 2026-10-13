import Foundation
import Testing
@testable import CastProtocol

/// `count` stereo frames, every sample `value`.
private func planar(_ count: Int, value: Float = 0.5) -> [[Float]] {
    [[Float](repeating: value, count: count), [Float](repeating: -value, count: count)]
}

private func decode(_ datagrams: [Data]) throws -> [MediaPacket] {
    try datagrams.map(MediaPacket.decode)
}

/// docs/protocol.md §3.3 on the wire: PCM packets of 5 ms (240 frames = 960 bytes), one fragment,
/// stream 1, flags 0, the timestamp being the index of the first sample at 48 kHz.
@Suite struct AudioPacketizerTests {
    @Test func aFiveMillisecondBufferBecomesOneAudioPacket() throws {
        var packetizer = AudioPacketizer()

        let packets = try decode(packetizer.datagrams(planar: planar(240), presentationTimeUs: 7_000_000))

        #expect(packets.count == 1)
        let header = packets[0].header
        #expect(header.stream == .audio)
        #expect(!header.keyframe && !header.codecConfig)
        #expect(header.sequence == 0 && header.frameId == 0)
        #expect(header.timestamp == 0)
        #expect(header.fragmentIndex == 0 && header.fragmentCount == 1)
        #expect(packets[0].payload.count == 960)
        #expect(packets[0].payload == PCMConverter.s16leInterleaved(planar: planar(240)))
    }

    @Test func sequenceAndFrameIdRiseByOnePerPacket() throws {
        var packetizer = AudioPacketizer()

        let packets = try decode(packetizer.datagrams(planar: planar(720), presentationTimeUs: 0))

        #expect(packets.map(\.header.sequence) == [0, 1, 2])
        #expect(packets.map(\.header.frameId) == [0, 1, 2])
        #expect(packets.map(\.header.timestamp) == [0, 240, 480])
    }

    @Test func sequenceWrapsAt65536() throws {
        var packetizer = AudioPacketizer(firstSequence: 65_535)

        let packets = try decode(packetizer.datagrams(planar: planar(480), presentationTimeUs: 0))

        #expect(packets.map(\.header.sequence) == [65_535, 0])
        #expect(packets.map(\.header.frameId) == [0, 1])
    }

    /// The timestamp counts samples from the first buffer, following the capture clock, not the
    /// number of buffers received.
    @Test func timestampsFollowTheCaptureClockInSamples() throws {
        var packetizer = AudioPacketizer()
        _ = try packetizer.datagrams(planar: planar(240), presentationTimeUs: 1_000_000)

        // 5 ms later: the next 240 frames follow without a hole.
        let next = try decode(packetizer.datagrams(planar: planar(240), presentationTimeUs: 1_005_000))

        #expect(next.map(\.header.timestamp) == [240])
    }

    /// 15 ms of missing audio (a hole above the 10 ms tolerance) is filled with silent packets, so the
    /// receiver's clock stays right.
    @Test func aHoleInTheCaptureIsFilledWithSilentPackets() throws {
        var packetizer = AudioPacketizer()
        _ = try packetizer.datagrams(planar: planar(240), presentationTimeUs: 0)

        let packets = try decode(packetizer.datagrams(planar: planar(240), presentationTimeUs: 20_000))

        // The second buffer starts at frame 960, a hole of 720 frames after the first packet.
        #expect(packets.map(\.header.timestamp) == [240, 480, 720, 960])
        #expect(packets[0].payload == Data(repeating: 0, count: 960))
        #expect(packets[3].payload == PCMConverter.s16leInterleaved(planar: planar(240)))
    }

    @Test func aBufferWithTheWrongChannelCountProducesNothing() throws {
        var packetizer = AudioPacketizer()

        let datagrams = try packetizer.datagrams(planar: [[Float](repeating: 0.1, count: 240)], presentationTimeUs: 0)

        #expect(datagrams.isEmpty)
    }

    @Test func theTimestampWrapsLikeTheHeaderField() throws {
        var packetizer = AudioPacketizer()
        _ = try packetizer.datagrams(planar: planar(240), presentationTimeUs: 0)

        // 2^32 / 48000 s = 89478.485 s; a restart (hole beyond 100 ms) lands the index there.
        let micros: Int64 = 89_478_485_333_333 + 5_000
        let packets = try decode(packetizer.datagrams(planar: planar(240), presentationTimeUs: micros))

        let frame = (micros * 48_000 + 500_000) / 1_000_000
        #expect(packets.map(\.header.timestamp) == [UInt32(truncatingIfNeeded: frame)])
        #expect(frame > Int64(UInt32.max))
    }
}
