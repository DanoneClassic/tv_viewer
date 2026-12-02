import Foundation

/// One buffer of captured system audio: Float32 samples, one array per channel (planar), as
/// ScreenCaptureKit delivers them.
public struct CapturedAudio: Sendable, Equatable {
    public let channels: [[Float]]
    /// Capture time of the first frame; the packetizer derives sample indexes from it.
    public let presentationTimeUs: Int64

    public init(channels: [[Float]], presentationTimeUs: Int64) {
        self.channels = channels
        self.presentationTimeUs = presentationTimeUs
    }
}

/// Hand-off from the audio capture to the audio sender, the counterpart of `FrameSink` for the
/// audio path. The capture never waits on the consumer: when the sender stalls, the oldest buffers
/// are dropped, because late audio is useless and the packetizer fills the hole with silence.
public final class AudioSink: Sendable {
    /// About 80-170 ms of capture buffers; the receiver itself drops audio older than 120 ms.
    static let capacity = 8

    /// The buffers to send; ends on `finish`, or throws the error given to `fail`.
    public let buffers: AsyncThrowingStream<CapturedAudio, Error>
    private let continuation: AsyncThrowingStream<CapturedAudio, Error>.Continuation

    public init() {
        (buffers, continuation) = AsyncThrowingStream.makeStream(
            of: CapturedAudio.self, throwing: Error.self, bufferingPolicy: .bufferingNewest(Self.capacity))
    }

    public func deliver(_ audio: CapturedAudio) {
        continuation.yield(audio)
    }

    public func fail(_ error: Error) {
        continuation.finish(throwing: error)
    }

    public func finish() {
        continuation.finish()
    }
}
