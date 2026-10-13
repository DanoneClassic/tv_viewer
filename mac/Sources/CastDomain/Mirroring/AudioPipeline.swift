import Foundation

/// The audio send path of one stream (T5.1): capture → packetize → send.
///
/// It runs on its own, apart from the video pipeline, so audio is never held up by an encoder that
/// is busy with a large frame: the only thing the two share is the sender, whose sends are
/// independent. The sender belongs to the video stream; audio never closes it.
/// The run ends only by cancellation or failure; either way capture is stopped.
public actor AudioPipeline: AudioStreaming {
    private let source: any AudioSource
    private var packetizer: any AudioPacketizing
    private let sender: any MediaSender
    private let capture: AudioCaptureConfiguration
    private let sink = AudioSink()

    public init(
        source: any AudioSource, packetizer: any AudioPacketizing, sender: any MediaSender,
        capture: AudioCaptureConfiguration
    ) {
        self.source = source
        self.packetizer = packetizer
        self.sender = sender
        self.capture = capture
    }

    /// Runs until cancelled (throws CancellationError) or until a stage fails (throws its error).
    public func run() async throws {
        do {
            try await source.start(capture, into: sink)
            for try await audio in sink.buffers {
                let datagrams = try packetizer.datagrams(for: audio)
                if !datagrams.isEmpty { try await sender.send(datagrams) }
            }
            try Task.checkCancellation()
            throw MirroringError.captureEnded
        } catch {
            await source.stop()
            sink.finish()
            throw error
        }
    }
}
