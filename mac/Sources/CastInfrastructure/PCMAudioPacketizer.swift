import CastDomain
import CastProtocol
import Foundation

/// The `AudioPacketizing` adapter: the domain's captured audio handed to CastProtocol's audio
/// packetizer (S16LE conversion, 5 ms chunks, headers). One instance per stream, as it holds the
/// counters and the half-built packet.
public struct PCMAudioPacketizer: AudioPacketizing {
    private var packetizer = AudioPacketizer()

    public init() {}

    public mutating func datagrams(for audio: CapturedAudio) throws -> [Data] {
        packetizer.datagrams(planar: audio.channels, presentationTimeUs: audio.presentationTimeUs)
    }
}
