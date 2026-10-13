import Foundation

/// One encoded H.264 access unit as the encoder emits it (AVCC), with what the wire needs.
public struct VideoAccessUnit: Sendable, Equatable {
    public let avcc: Data
    public let nalLengthSize: Int
    public let isKeyframe: Bool
    /// SPS then PPS; written before the NALs (docs/protocol.md §3.2).
    public let parameterSets: [Data]
    public let presentationTimeUs: Int64

    public init(avcc: Data, nalLengthSize: Int, isKeyframe: Bool, parameterSets: [Data], presentationTimeUs: Int64) {
        self.avcc = avcc
        self.nalLengthSize = nalLengthSize
        self.isKeyframe = isKeyframe
        self.parameterSets = parameterSets
        self.presentationTimeUs = presentationTimeUs
    }
}

/// The video stream's send side of docs/protocol.md §3: AVCC to Annex-B, fragments of at most
/// 1184 bytes, 16-byte headers with KEYFRAME/CODEC_CONFIG flags and a 90 kHz timestamp.
/// Owns the stream's sequence and frameId counters, so one instance serves one stream.
public struct VideoAccessUnitPacketizer: Sendable {
    static let videoClockHz: Int64 = 90_000
    static let microsPerSecond: Int64 = 1_000_000

    private var packetizer = Packetizer()

    public init() {}

    /// The datagrams for one access unit, in send order; none for an empty one.
    public mutating func datagrams(for unit: VideoAccessUnit) throws -> [Data] {
        let annexB = try AnnexB.convert(avcc: unit.avcc, nalLengthSize: unit.nalLengthSize, parameterSets: unit.parameterSets)
        let timestamp = Self.videoTimestamp(microseconds: unit.presentationTimeUs)
        return packetizer.packetize(annexB).map { fragment in
            MediaPacket(
                header: MediaPacketHeader(
                    stream: .video,
                    keyframe: unit.isKeyframe,
                    codecConfig: unit.isKeyframe && !unit.parameterSets.isEmpty,
                    sequence: fragment.sequence,
                    frameId: fragment.frameId,
                    timestamp: timestamp,
                    fragmentIndex: fragment.fragmentIndex,
                    fragmentCount: fragment.fragmentCount),
                payload: fragment.payload
            ).encode()
        }
    }

    /// 90 kHz ticks, wrapping at 2³² like the header field. Whole seconds are scaled apart from
    /// the rest, so no uptime makes the multiplication overflow.
    static func videoTimestamp(microseconds: Int64) -> UInt32 {
        let seconds = microseconds / microsPerSecond
        let rest = microseconds % microsPerSecond
        return UInt32(truncatingIfNeeded: seconds &* videoClockHz &+ rest * videoClockHz / microsPerSecond)
    }
}
