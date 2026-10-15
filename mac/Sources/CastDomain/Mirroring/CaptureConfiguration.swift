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

/// How the Mac picture gets into a stream of the TV's aspect ratio (ADR-009): `stretch` squeezes the
/// whole display into it (a little distortion when the shapes differ), `crop` takes the display's
/// centre of the stream's shape (nothing distorted, the edges are cut).
public enum ScreenFit: Sendable, Equatable {
    case stretch
    case crop
}

/// A rectangle of a display, in that display's own units (points for ScreenCaptureKit).
public struct CaptureRegion: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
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
    public let fit: ScreenFit

    public init(for stream: StreamConfig, displayId: UInt32? = nil, fit: ScreenFit = .stretch) {
        self.displayId = displayId
        self.fit = fit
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

    /// The part of a display of `display` size to capture, or nil for all of it. Cropping takes the
    /// largest centred region with the stream's aspect ratio.
    public func sourceRegion(ofDisplay display: Resolution) -> CaptureRegion? {
        guard fit == .crop else { return nil }
        let displayWidth = Double(display.width)
        let displayHeight = Double(display.height)
        var width = displayWidth
        var height = width * Double(size.height) / Double(size.width)
        if height > displayHeight {
            height = displayHeight
            width = height * Double(size.width) / Double(size.height)
        }
        return CaptureRegion(x: (displayWidth - width) / 2, y: (displayHeight - height) / 2, width: width, height: height)
    }
}
