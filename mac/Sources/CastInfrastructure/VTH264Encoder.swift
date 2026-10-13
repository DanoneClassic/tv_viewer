import CastDomain
import CoreMedia
import Foundation
import VideoToolbox

public enum VideoEncoderError: Error, Equatable, Sendable {
    case sessionCreationFailed(OSStatus)
    case propertyRejected(String, OSStatus)
    case encodeFailed(OSStatus)
    /// The encoder was invalidated; it takes no more frames.
    case invalidated
}

/// The `VideoEncoder` adapter over a VideoToolbox compression session (T4.2): real time,
/// low-latency rate control, no reordering, configured by `VTEncoderConfiguration`.
/// Each `encode` waits for that frame's output; with no frame delay that is one frame time at most.
/// Unchecked Sendable: `session` is only touched under `lock`.
public final class VTH264Encoder: VideoEncoder, @unchecked Sendable {
    public typealias Image = PixelBufferImage

    private static let microsecondTimescale: CMTimeScale = 1_000_000

    private let lock = NSLock()
    private var session: VTCompressionSession?

    public init(settings: EncoderSettings) throws {
        var created: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(settings.size.width),
            height: Int32(settings.size.height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: VTEncoderConfiguration.encoderSpecification(for: settings) as CFDictionary,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &created)
        guard status == noErr, let created else { throw VideoEncoderError.sessionCreationFailed(status) }
        do {
            try Self.apply(VTEncoderConfiguration.requiredProperties(for: settings), to: created) { _ in false }
            try Self.apply(VTEncoderConfiguration.bestEffortProperties(for: settings), to: created) { _ in true }
        } catch {
            VTCompressionSessionInvalidate(created)
            throw error
        }
        VTCompressionSessionPrepareToEncodeFrames(created)
        session = created
    }

    deinit {
        invalidate()
    }

    public func encode(_ frame: CapturedFrame<PixelBufferImage>, forceKeyframe: Bool) async throws -> EncodedFrame? {
        PixelBufferColour.tagBT709(frame.image.pixelBuffer)
        return try await withCheckedThrowingContinuation { continuation in
            let reply = EncodeReply(continuation)
            let submitted: Result<Void, VideoEncoderError> = lock.withLock {
                guard let session else { return .failure(.invalidated) }
                let status = VTCompressionSessionEncodeFrame(
                    session,
                    imageBuffer: frame.image.pixelBuffer,
                    presentationTimeStamp: CMTime(value: frame.presentationTimeUs, timescale: Self.microsecondTimescale),
                    duration: .invalid,
                    frameProperties: VTEncoderConfiguration.frameProperties(forceKeyframe: forceKeyframe)
                        .map { $0 as CFDictionary },
                    infoFlagsOut: nil
                ) { status, flags, sample in
                    reply.finish(Self.output(status: status, flags: flags, sample: sample))
                }
                return status == noErr ? .success(()) : .failure(.encodeFailed(status))
            }
            if case .failure(let error) = submitted { reply.finish(.failure(error)) }
        }
    }

    public func setRate(_ rate: RateControl) throws {
        try lock.withLock {
            guard let session else { throw VideoEncoderError.invalidated }
            try Self.apply(VTEncoderConfiguration.rateProperties(for: rate), to: session, tolerating: VTEncoderConfiguration.isBestEffort)
        }
    }

    /// Flushes the frames in flight, so every pending `encode` returns, then releases the session.
    public func invalidate() {
        let ending = lock.withLock { () -> VTCompressionSession? in
            defer { session = nil }
            return session
        }
        guard let ending else { return }
        VTCompressionSessionCompleteFrames(ending, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(ending)
    }

    /// What one output callback means: an error, a dropped frame (nil) or an access unit.
    static func output(status: OSStatus, flags: VTEncodeInfoFlags, sample: CMSampleBuffer?) -> Result<EncodedFrame?, Error> {
        guard status == noErr else { return .failure(VideoEncoderError.encodeFailed(status)) }
        guard let sample, !flags.contains(.frameDropped) else { return .success(nil) }
        return Result { try VTSampleReader.encodedFrame(from: sample) }
    }

    private static func apply(
        _ properties: [CFString: Any],
        to session: VTCompressionSession,
        tolerating isTolerated: (CFString) -> Bool
    ) throws {
        for (key, value) in properties {
            let status = VTSessionSetProperty(session, key: key, value: value as AnyObject)
            if status != noErr, !isTolerated(key) {
                throw VideoEncoderError.propertyRejected(key as String, status)
            }
        }
    }
}

/// Resumes one `encode` exactly once, whichever of the submit failure or the output callback
/// comes first. Unchecked Sendable: `continuation` is only touched under `lock`.
private final class EncodeReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<EncodedFrame?, Error>?

    init(_ continuation: CheckedContinuation<EncodedFrame?, Error>) {
        self.continuation = continuation
    }

    func finish(_ result: Result<EncodedFrame?, Error>) {
        let pending = lock.withLock { () -> CheckedContinuation<EncodedFrame?, Error>? in
            defer { continuation = nil }
            return continuation
        }
        pending?.resume(with: result)
    }
}
