import CastDomain
import CoreGraphics
import CoreMedia
import Foundation
import ScreenCaptureKit

public enum ScreenCaptureError: Error, Equatable, Sendable {
    /// The chosen display is not connected, or there is no display at all.
    case noDisplay
}

/// The `ScreenSource` adapter over ScreenCaptureKit (T4.1): one display, no windows excluded,
/// configured by `SCKCaptureMapping`. Frames go straight into the sink from the capture queue.
/// Unchecked Sendable: `stream` and `sink` are only touched under `lock`.
public final class SCKScreenSource: NSObject, ScreenSource, @unchecked Sendable {
    public typealias Image = PixelBufferImage

    private let queue = DispatchQueue(label: "dev.tvcast.screen-capture", qos: .userInteractive)
    private let lock = NSLock()
    private var stream: SCStream?
    private var sink: FrameSink<PixelBufferImage>?

    override public init() {
        super.init()
    }

    public func start(_ configuration: CaptureConfiguration, into sink: FrameSink<PixelBufferImage>) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let chosen = configuration.display(among: content.displays.map(\.displayID), main: CGMainDisplayID())
        guard let display = content.displays.first(where: { $0.displayID == chosen }) else {
            throw ScreenCaptureError.noDisplay
        }
        let stream = SCStream(
            filter: SCContentFilter(display: display, excludingWindows: []),
            configuration: SCKCaptureMapping.streamConfiguration(
                for: configuration, displaySize: Resolution(width: display.width, height: display.height)),
            delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        lock.withLock {
            self.stream = stream
            self.sink = sink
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
        try? running.removeStreamOutput(self, type: .screen)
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

    private var currentSink: FrameSink<PixelBufferImage>? {
        lock.withLock { sink }
    }
}

extension SCKScreenSource: SCStreamOutput {
    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let frame = SCKCaptureMapping.capturedFrame(from: sampleBuffer) else { return }
        currentSink?.deliver(frame)
    }
}

extension SCKScreenSource: SCStreamDelegate {
    /// The display went away, the permission was revoked, or the system stopped the capture.
    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        currentSink?.fail(error)
    }
}
