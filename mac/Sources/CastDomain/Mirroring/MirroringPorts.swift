import Foundation

/// Turns encoded access units into media datagrams (docs/protocol.md §3: Annex-B, fragments,
/// headers). The adapter wraps CastProtocol, which the domain may not import. It owns the
/// stream's counters, so it is called one frame at a time, in order.
public protocol VideoPacketizing: Sendable {
    mutating func datagrams(for frame: EncodedFrame) throws -> [Data]
}

/// Sends media datagrams to the receiver's UDP port.
public protocol MediaSender: Sendable {
    /// Sends one frame's datagrams in order. Returns once they are handed to the network.
    func send(_ datagrams: [Data]) async throws

    func close()
}

/// Something worth telling the user that happened inside a stream that keeps running.
public enum StreamNotice: Sendable, Equatable {
    /// The sound stopped (capture or sender failed); the picture goes on.
    case audioFailed
}

/// One running media stream, as the session driver sees it (`MirroringPipeline` is one).
public protocol MirroringStream: Sendable {
    /// Runs until the calling task is cancelled or the stream fails.
    func run() async throws
    func forceKeyframe() async
    func setBitrate(_ bitrate: Int) async throws
    /// What happens inside the running stream that does not end it. Finishes when the stream ends.
    /// A stream with nothing to announce keeps the default, which is empty.
    var notices: AsyncStream<StreamNotice> { get }
}

extension MirroringStream {
    public var notices: AsyncStream<StreamNotice> {
        AsyncStream { $0.finish() }
    }
}

/// Builds the stream for `startMirroring`: capture, encoder, packetizer and a sender to
/// `mediaPort` on `host` (the address the control connection reached, see `MediaHostSelection`).
public protocol MirroringFactory: Sendable {
    func makeStream(_ start: StreamStart, host: PeerAddress, mediaPort: Int) throws -> any MirroringStream
}

extension MirroringPipeline: MirroringStream {}

public enum MirroringError: Error, Equatable, Sendable {
    /// The capture stopped although nobody asked it to.
    case captureEnded
}

/// The display the stream captures (the main display), as the stream planner sees it.
public protocol CaptureDisplay: Sendable {
    /// Its size in pixels (not points), or nil when there is no display to capture.
    func pixelSize() -> Resolution?
}
