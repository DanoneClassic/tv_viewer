import Foundation

/// The video send path of one stream (T4.3): capture → encode → packetize → send.
///
/// Latency first: captured frames meet the encoder through a `FrameSink`, where a newer frame
/// replaces a waiting one (drop the oldest, never queue). Nothing is dropped after encoding,
/// because a lost P-frame would break decoding until the next keyframe.
/// The run ends only by cancellation or failure; either way capture is stopped, the encoder
/// released and the sender closed.
///
/// The keyframe hold-off (docs/protocol.md §5.4) runs on `clock`, the sender's monotonic clock,
/// read when a KEYFRAME_REQUEST arrives and when an encoded frame comes out of the encoder, and
/// slept on until a deferred keyframe is due. The frames' presentation times are not used for
/// it: a static screen captures nothing, so they stop.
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
    private let clock: any SleepingClock
    private var deferredKeyframe: Task<Void, Never>?

    /// `bitrate` is what `encoder` was set up with.
    public init(
        source: any ScreenSource<Image>,
        encoder: any VideoEncoder<Image>,
        packetizer: any VideoPacketizing,
        sender: any MediaSender,
        capture: CaptureConfiguration,
        bitrate: Int,
        clock: any SleepingClock
    ) {
        self.source = source
        self.encoder = encoder
        self.packetizer = packetizer
        self.sender = sender
        self.capture = capture
        self.bitrate = bitrate
        self.clock = clock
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
    /// static screen captures nothing new to carry the keyframe: at once, or when the hold-off
    /// after the last IDR ends.
    public func forceKeyframe() {
        switch keyframes.request(atMs: clock.nowMs()) {
        case .now: sink.redeliverLatest()
        case .deferred(let untilMs): deferKeyframe(untilMs: untilMs)
        case .alreadyDeferred: break
        }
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
        keyframes.encoded(isKeyframe: encoded.isKeyframe, atMs: clock.nowMs())
        try await sender.send(try packetizer.datagrams(for: encoded))
    }

    private func deferKeyframe(untilMs: Int64) {
        deferredKeyframe = Task { [clock] in
            guard (try? await clock.sleep(untilMs: untilMs)) != nil else { return }
            await self.holdOffEnded()
        }
    }

    private func holdOffEnded() {
        keyframes.holdOffEnded()
        sink.redeliverLatest()
    }

    private func release() async {
        deferredKeyframe?.cancel()
        await source.stop()
        sink.finish()
        encoder.invalidate()
        sender.close()
    }
}
