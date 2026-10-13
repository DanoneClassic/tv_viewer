import CastDomain
import CoreGraphics

/// The `CaptureDisplay` of this Mac: the main display, which `SCKScreenSource` captures when no
/// display is chosen. Its size is the current mode's backing pixels (a Retina "looks like
/// 1512×982" mode is 3024×1964), since the capture scales from those.
public struct MainCaptureDisplay: CaptureDisplay {
    public init() {}

    public func pixelSize() -> Resolution? {
        guard let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { return nil }
        return Resolution(width: mode.pixelWidth, height: mode.pixelHeight)
    }
}
