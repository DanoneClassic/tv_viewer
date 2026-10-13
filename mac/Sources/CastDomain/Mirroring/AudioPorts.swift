import Foundation

/// The system-audio capture port (T5.1). The adapter pushes every buffer into the sink from its
/// own queue and never waits on the consumer: back-pressure is the sink's job.
public protocol AudioSource: Sendable {
    /// Starts capturing into `sink`. Throws when capture cannot start (no permission, no display).
    /// A failure after start goes to `sink.fail`.
    func start(_ configuration: AudioCaptureConfiguration, into sink: AudioSink) async throws

    /// Stops capturing. Safe to call when not started.
    func stop() async
}

/// Turns captured audio into media datagrams (docs/protocol.md §3.3: 5 ms PCM packets). The adapter
/// wraps CastProtocol, which the domain may not import. It owns the stream's counters and the
/// half-built packet, so it is called one buffer at a time, in order. A buffer may complete no
/// packet, one, or several.
public protocol AudioPacketizing: Sendable {
    mutating func datagrams(for audio: CapturedAudio) throws -> [Data]
}

/// The audio half of a running stream, as `AudioMirroringStream` sees it.
public protocol AudioStreaming: Sendable {
    /// Runs until the calling task is cancelled or the audio fails.
    func run() async throws
}
