import Foundation

/// One encoded H.264 access unit as the encoder emits it: AVCC (length-prefixed NALs).
/// The wire conversion to Annex-B happens later (docs/protocol.md §3.2).
public struct EncodedFrame: Sendable, Equatable {
    public let data: Data
    /// Bytes in each NAL length prefix (normally 4).
    public let nalLengthSize: Int
    public let isKeyframe: Bool
    /// SPS then PPS on keyframes; empty otherwise.
    public let parameterSets: [Data]
    public let presentationTimeUs: Int64

    public init(data: Data, nalLengthSize: Int, isKeyframe: Bool, parameterSets: [Data], presentationTimeUs: Int64) {
        self.data = data
        self.nalLengthSize = nalLengthSize
        self.isKeyframe = isKeyframe
        self.parameterSets = parameterSets
        self.presentationTimeUs = presentationTimeUs
    }
}

/// The video encoder port (T4.2), set up from `EncoderSettings` by the adapter.
public protocol VideoEncoder<Image>: Sendable {
    associatedtype Image: Sendable

    /// Encodes one frame and returns its access unit, or nil when the encoder dropped it.
    /// Calls are made one at a time; presentation times must rise.
    func encode(_ frame: CapturedFrame<Image>, forceKeyframe: Bool) async throws -> EncodedFrame?

    /// Changes the bitrate of the running encoder; it is never restarted (docs/protocol.md §5.1).
    func setRate(_ rate: RateControl) throws

    /// Releases the encoder; later calls fail.
    func invalidate()
}
