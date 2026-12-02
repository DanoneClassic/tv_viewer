import CastDomain
import CoreGraphics
import CoreMedia
import Foundation
import ScreenCaptureKit

/// The `AudioSource` adapter over ScreenCaptureKit (T5.1): the system audio of the main display's
/// session, as a stream of its own, apart from the screen's, so audio never queues behind video.
/// Buffers go straight into the sink from the capture queue.
/// Unchecked Sendable: `stream`, `sink` and `channelCount` are only touched under `lock`.
public final class SCKAudioSource: NSObject, AudioSource, @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.tvcast.audio-capture", qos: .userInteractive)
    private let lock = NSLock()
    private var stream: SCStream?
    private var sink: AudioSink?
    private var channelCount = 0

    override public init() {
        super.init()
    }

    public func start(_ configuration: AudioCaptureConfiguration, into sink: AudioSink) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else { throw ScreenCaptureError.noDisplay }
        let stream = SCStream(
            filter: SCContentFilter(display: display, excludingWindows: []),
            configuration: SCKAudioMapping.streamConfiguration(for: configuration),
            delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        lock.withLock {
            self.stream = stream
            self.sink = sink
            self.channelCount = configuration.channels
        }
        do {
            try await stream.startCapture()
        } catch {
            _ = detach()
            throw error
        }
    }

    public func stop() async {
        guard let running = detach() else { return }
        try? running.removeStreamOutput(self, type: .audio)
        try? await running.stopCapture()
    }

    /// Forgets the running stream and its sink, so late callbacks go nowhere; returns the stream.
    private func detach() -> SCStream? {
        lock.withLock {
            defer {
                stream = nil
                sink = nil
            }
            return stream
        }
    }

    private var current: (sink: AudioSink, channelCount: Int)? {
        lock.withLock { sink.map { (sink: $0, channelCount: channelCount) } }
    }
}

extension SCKAudioSource: SCStreamOutput {
    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, let current,
              let audio = SCKAudioMapping.capturedAudio(from: sampleBuffer, channelCount: current.channelCount)
        else { return }
        current.sink.deliver(audio)
    }
}

extension SCKAudioSource: SCStreamDelegate {
    /// The permission was revoked, or the system stopped the capture.
    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        current?.sink.fail(error)
    }
}
