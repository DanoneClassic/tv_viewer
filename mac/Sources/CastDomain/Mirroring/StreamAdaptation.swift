import Foundation

/// The adaptive side of one running stream (docs/protocol.md §5.1): receiver reports go in, and
/// whenever the AIMD controller changes the bitrate the new video settings come out, ready for
/// STREAM_RECONFIGURE and the encoder. Everything but the bitrate stays as negotiated.
public struct StreamAdaptation: Sendable, Equatable {
    public private(set) var video: StreamConfig
    private var controller: BitrateController

    public init(video: StreamConfig) {
        self.video = video
        self.controller = BitrateController(bitrate: video.bitrate, maxBitrate: video.maxBitrate)
    }

    /// The reconfigured video when `report` changed the bitrate, nil otherwise.
    @discardableResult
    public mutating func apply(_ report: ReceiverReport) -> StreamConfig? {
        guard let bitrate = controller.handle(report) else { return nil }
        video = StreamConfig(
            codec: video.codec, resolution: video.resolution, fps: video.fps, bitrate: bitrate, maxBitrate: video.maxBitrate)
        return video
    }
}
