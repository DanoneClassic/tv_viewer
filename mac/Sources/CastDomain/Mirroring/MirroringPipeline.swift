import Foundation

/// The video send path of one stream (T4.3): capture → encode → packetize → send.
///
/// Latency first: captured frames meet the encoder through a `FrameSink`, where a newer frame
/// replaces a waiting one (drop the oldest, never queue). Nothing is dropped after encoding,
/// because a lost P-frame would break decoding until the next keyframe.
/// The run ends only by cancellation or failure; either way capture is stopped, the encoder
/// released and the sender closed.
public actor MirroringPipeline<Image: Sendable> {
    private let source: any ScreenSource<Image>
    private let encoder: any VideoEncoder<Image>
    private var packetizer: any VideoPacketizing
    private let sender: any MediaSender
    private let capture: CaptureConfiguration
    private let sink = FrameSink<Image>()
    private var keyframes = KeyframeScheduler()
    private var timestamps = RisingTimestamps()
    private var bitrate: Int

    /// `bitrate` is what `encoder` was set up with.
    public init(
        source: any ScreenSource<Image>,
        encoder: any VideoEncoder<Image>,
        packetizer: any VideoPacketizing,
        sender: any MediaSender,
        capture: CaptureConfiguration,
        bitrate: Int
    ) {
        self.source = source
        self.encoder = encoder
        self.packetizer = packetizer
        self.sender = sender
        self.capture = capture
        self.bitrate = bitrate
    }

    /// Runs until cancelled (throws CancellationError) or until a stage fails (throws its error).
    public func run() async throws {
        do {
            try await source.start(capture, into: sink)
            for try await frame in sink.frames {
                try await encodeAndSend(frame)
            }
            try Task.checkCancellation()
            throw MirroringError.captureEnded
        } catch {
            await release()
            throw error
        }
    }

    /// KEYFRAME_REQUEST (docs/protocol.md §5.4). The latest frame is offered again, because a
    /// static screen captures nothing new to carry the keyframe.
    public func forceKeyframe() {
        keyframes.request()
        sink.redeliverLatest()
    }

    /// A new bitrate from the AIMD controller, applied to the running encoder.
    public func setBitrate(_ newBitrate: Int) throws {
        guard newBitrate != bitrate else { return }
        try encoder.setRate(RateControl(bitrate: newBitrate))
        bitrate = newBitrate
    }

    private func encodeAndSend(_ captured: CapturedFrame<Image>) async throws {
        let frame = CapturedFrame(image: captured.image, presentationTimeUs: timestamps.stamp(captured.presentationTimeUs))
        guard let encoded = try await encoder.encode(frame, forceKeyframe: keyframes.forcesNextFrame) else { return }
        keyframes.encoded(isKeyframe: encoded.isKeyframe)
        try await sender.send(try packetizer.datagrams(for: encoded))
    }

    private func release() async {
        await source.stop()
        sink.finish()
        encoder.invalidate()
        sender.close()
    }
}
