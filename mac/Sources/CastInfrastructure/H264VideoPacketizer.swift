import CastDomain
import CastProtocol
import Foundation

/// The `VideoPacketizing` adapter: the domain's encoded frame handed to CastProtocol's video
/// packetizer (Annex-B, fragments, headers). One instance per stream, as it holds the counters.
public struct H264VideoPacketizer: VideoPacketizing {
    private var packetizer = VideoAccessUnitPacketizer()

    public init() {}

    public mutating func datagrams(for frame: EncodedFrame) throws -> [Data] {
        try packetizer.datagrams(
            for: VideoAccessUnit(
                avcc: frame.data,
                nalLengthSize: frame.nalLengthSize,
                isKeyframe: frame.isKeyframe,
                parameterSets: frame.parameterSets,
                presentationTimeUs: frame.presentationTimeUs))
    }
}
