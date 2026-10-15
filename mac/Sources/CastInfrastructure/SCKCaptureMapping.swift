import CastDomain
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

/// A captured pixel buffer, handed from the capture queue to the encoder.
/// Unchecked Sendable: the capture never writes to a buffer it has delivered, and VideoToolbox
/// only reads it.
public struct PixelBufferImage: @unchecked Sendable {
    public let pixelBuffer: CVPixelBuffer

    public init(pixelBuffer: CVPixelBuffer) {
        self.pixelBuffer = pixelBuffer
    }
}

/// Translations between the domain's capture vocabulary and ScreenCaptureKit, kept apart from
/// `SCKScreenSource` so they are unit-tested without the Screen Recording permission.
enum SCKCaptureMapping {
    /// `displaySize` is the captured display in points, which `sourceRect` is measured in.
    static func streamConfiguration(for capture: CaptureConfiguration, displaySize: Resolution) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = capture.size.width
        configuration.height = capture.size.height
        configuration.minimumFrameInterval = CMTime(
            value: capture.minimumFrameInterval.value, timescale: capture.minimumFrameInterval.timescale)
        configuration.pixelFormat = capture.pixelFormat.fourCC
        configuration.showsCursor = capture.showsCursor
        configuration.queueDepth = capture.queueDepth
        configuration.capturesAudio = false
        // BT.709 matches the colour description the H.264 encoder writes into the stream.
        configuration.colorMatrix = kCVImageBufferYCbCrMatrix_ITU_R_709_2
        configuration.colorSpaceName = CGColorSpace.itur_709
        // The stream already has the TV's shape: scale the source into all of it (a crop has the same shape).
        configuration.preservesAspectRatio = false
        if let region = capture.sourceRegion(ofDisplay: displaySize) {
            configuration.sourceRect = CGRect(x: region.x, y: region.y, width: region.width, height: region.height)
        }
        return configuration
    }

    static func frameStatus(_ status: SCFrameStatus) -> CaptureFrameStatus? {
        switch status {
        case .complete: .complete
        case .idle: .idle
        case .blank: .blank
        case .suspended: .suspended
        case .started: .started
        case .stopped: .stopped
        @unknown default: nil
        }
    }

    /// The frame to encode, or nil when the sample carries no new image (idle, blank, …) or no time.
    static func capturedFrame(from sample: CMSampleBuffer) -> CapturedFrame<PixelBufferImage>? {
        guard status(of: sample)?.carriesNewImage == true,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { return nil }
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        guard let micros = PresentationTime.microseconds(value: time.value, timescale: time.timescale) else {
            return nil
        }
        return CapturedFrame(image: PixelBufferImage(pixelBuffer: pixelBuffer), presentationTimeUs: micros)
    }

    private static func status(of sample: CMSampleBuffer) -> CaptureFrameStatus? {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus) else { return nil }
        return frameStatus(status)
    }
}
