import Foundation

/// Hand-off from the capture to the encoder with the latency-first back-pressure of T4.3: at most
/// one frame waits, and a newer frame replaces it (drop the oldest, never queue). Dropping happens
/// here, before encoding, because an encoded P-frame can never be dropped without breaking the
/// receiver's decoding until the next keyframe.
/// Unchecked Sendable: `latest` and `dropped` are only touched under `lock`.
public final class FrameSink<Image: Sendable>: @unchecked Sendable {
    public typealias Frame = CapturedFrame<Image>

    /// The frames to encode; ends on `finish`, or throws the error given to `fail`.
    public let frames: AsyncThrowingStream<Frame, Error>
    private let continuation: AsyncThrowingStream<Frame, Error>.Continuation
    private let lock = NSLock()
    private var latest: Frame?
    private var dropped = 0

    public init() {
        (frames, continuation) = AsyncThrowingStream.makeStream(
            of: Frame.self, throwing: Error.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Frames replaced while waiting, for diagnostics.
    public var droppedFrames: Int {
        lock.withLock { dropped }
    }

    public func deliver(_ frame: Frame) {
        lock.withLock {
            latest = frame
            offer(frame)
        }
    }

    /// Offers the newest captured frame once more; a static screen sends no new ones, but a forced
    /// keyframe needs an image. A newer frame that arrives meanwhile still replaces it.
    public func redeliverLatest() {
        lock.withLock {
            if let latest { offer(latest) }
        }
    }

    public func fail(_ error: Error) {
        continuation.finish(throwing: error)
    }

    public func finish() {
        continuation.finish()
    }

    /// Call with `lock` held, so a redelivery cannot overtake a newer frame.
    private func offer(_ frame: Frame) {
        if case .dropped = continuation.yield(frame) { dropped += 1 }
    }
}
