import CastDomain
import CoreGraphics

/// The `DisplayList` of this Mac: the active displays (a mirrored copy counts once), the main one
/// first. Sizes are the current mode's backing pixels, like `MainCaptureDisplay`.
public struct SystemDisplayList: DisplayList {
    /// More displays than a Mac can drive at once.
    private static let capacity = 16

    public init() {}

    public func displays() -> [DisplayOption] {
        var ids = [CGDirectDisplayID](repeating: 0, count: Self.capacity)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        let main = CGMainDisplayID()
        let options = ids.prefix(Int(count)).compactMap { id in
            CGDisplayCopyDisplayMode(id).map {
                DisplayOption(id: id, size: Resolution(width: $0.pixelWidth, height: $0.pixelHeight), isMain: id == main)
            }
        }
        return options.filter(\.isMain) + options.filter { !$0.isMain }
    }
}
