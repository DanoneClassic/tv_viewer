import Foundation

/// A frame duration as a rational number of seconds (`value / timescale`), the shape CMTime takes.
public struct FrameInterval: Sendable, Equatable {
    public let value: Int64
    public let timescale: Int32

    public init(value: Int64, timescale: Int32) {
        self.value = value
        self.timescale = timescale
    }
}

/// Pixel formats the capture can deliver. Only the one the H.264 encoder takes without a
/// conversion pass is offered.
public enum CapturePixelFormat: Sendable, Equatable {
    /// kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange.
    case yuv420VideoRange

    /// The CoreVideo FourCC.
    public var fourCC: UInt32 {
        switch self {
        case .yuv420VideoRange: 0x3432_3076 // '420v'
        }
    }
}

/// What the screen capture is asked for (T4.1), as plain data: the adapter copies it into
/// SCStreamConfiguration and decides nothing itself.
public struct CaptureConfiguration: Sendable, Equatable {
    /// Surfaces in flight between capture and encoder: one being encoded, one waiting, one being filled.
    static let surfaceQueueDepth = 3

    /// nil captures the main display.
    public let displayId: UInt32?
    /// Output size; the capture scales the display into it.
    public let size: Resolution
    public let framesPerSecond: Int
    public let minimumFrameInterval: FrameInterval
    public let pixelFormat: CapturePixelFormat
    public let showsCursor: Bool
    public let queueDepth: Int

    public init(for stream: StreamConfig, displayId: UInt32? = nil) {
        self.displayId = displayId
        self.size = stream.resolution
        self.framesPerSecond = stream.fps
        self.minimumFrameInterval = FrameInterval(value: 1, timescale: Int32(clamping: stream.fps))
        self.pixelFormat = .yuv420VideoRange
        self.showsCursor = true
        self.queueDepth = Self.surfaceQueueDepth
    }

    /// The display to capture among the connected ones: the chosen one while it is connected,
    /// otherwise the main display, or the first one when the main is not offered.
    public func display(among available: [UInt32], main: UInt32) -> UInt32? {
        if let displayId { return available.contains(displayId) ? displayId : nil }
        return available.contains(main) ? main : available.first
    }
}
