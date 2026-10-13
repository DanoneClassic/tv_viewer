import Foundation

/// One captured screen image. `Image` is opaque to the domain (a pixel buffer on the Mac).
public struct CapturedFrame<Image: Sendable>: Sendable {
    public let image: Image
    /// Capture time; the pipeline only relies on it rising with every new frame.
    public let presentationTimeUs: Int64

    public init(image: Image, presentationTimeUs: Int64) {
        self.image = image
        self.presentationTimeUs = presentationTimeUs
    }
}

extension CapturedFrame: Equatable where Image: Equatable {}

/// What the capture says about a frame callback (SCFrameStatus). Idle callbacks repeat the
/// previous image without pixels; only complete ones are worth encoding.
public enum CaptureFrameStatus: Sendable, Equatable, CaseIterable {
    case complete
    case idle
    case blank
    case suspended
    case started
    case stopped

    public var carriesNewImage: Bool {
        self == .complete
    }
}

/// The screen capture port (T4.1). The adapter pushes every new image into the sink, from its own
/// queue, and never waits on the consumer: back-pressure is the sink's job.
public protocol ScreenSource<Image>: Sendable {
    associatedtype Image: Sendable

    /// Starts capturing into `sink`. Throws when capture cannot start (no permission, no display).
    /// A failure after start goes to `sink.fail`.
    func start(_ configuration: CaptureConfiguration, into sink: FrameSink<Image>) async throws

    /// Stops capturing. Safe to call when not started.
    func stop() async
}
