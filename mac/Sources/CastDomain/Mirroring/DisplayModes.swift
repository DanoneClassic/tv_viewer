import Foundation

/// One mode a Mac display can run in (T8.7): what it looks like (points), its backing pixels and
/// its refresh rate. `id` is the system's id for the mode.
public struct DisplayModeOption: Sendable, Equatable {
    public let id: Int32
    public let size: Resolution
    public let pixelSize: Resolution
    public let refreshHz: Double

    public init(id: Int32, size: Resolution, pixelSize: Resolution, refreshHz: Double) {
        self.id = id
        self.size = size
        self.pixelSize = pixelSize
        self.refreshHz = refreshHz
    }

    /// A Retina ("looks like") mode: more pixels than points.
    public var isHiDPI: Bool { pixelSize.width > size.width }
}

/// The display modes of the Mac's displays (T8.7). Switching is for this login session only, so
/// the system puts the old mode back if the app quits or crashes.
public protocol DisplayModes: Sendable {
    func modes(of display: UInt32) -> [DisplayModeOption]
    func currentMode(of display: UInt32) -> DisplayModeOption?
    func switchMode(of display: UInt32, to mode: DisplayModeOption) throws
    /// Puts every display back in the mode it had before the first switch.
    func restore()
}

/// docs/architecture.md "Match TV display mode (T8.7)": which mode fills the TV.
public enum DisplayModeChooser {
    /// ±0.5 %, as a fraction in integers.
    static let aspectToleranceNumerator = 5
    static let aspectToleranceDenominator = 1_000

    /// Among the modes with the TV's aspect ratio: the largest pixel size not above min(TV, limit),
    /// then, between modes with the same pixels, the larger desktop (1920×1080 at 1x, not "looks
    /// like 960×540" HiDPI), then the current refresh rate. nil: keep the current mode.
    public static func choose(
        from modes: [DisplayModeOption], current: DisplayModeOption?, tv: Resolution, limit: Resolution
    ) -> DisplayModeOption? {
        let target = Resolution(width: min(tv.width, limit.width), height: min(tv.height, limit.height))
        let candidates = modes.filter { hasAspect(of: tv, $0.pixelSize) && fits($0.pixelSize, in: target) }
        return candidates.max { ranks($0, below: $1, current: current) }
    }

    /// Integer cross-multiplication: |w·H − h·W| ≤ 0.5 % of h·W.
    static func hasAspect(of tv: Resolution, _ size: Resolution) -> Bool {
        guard tv.width > 0, tv.height > 0 else { return false }
        let difference = abs(size.width * tv.height - size.height * tv.width)
        return difference * aspectToleranceDenominator <= aspectToleranceNumerator * size.height * tv.width
    }

    private static func fits(_ size: Resolution, in target: Resolution) -> Bool {
        size.width <= target.width && size.height <= target.height
    }

    /// Whether `lhs` is a worse choice than `rhs`.
    private static func ranks(_ lhs: DisplayModeOption, below rhs: DisplayModeOption, current: DisplayModeOption?) -> Bool {
        (area(lhs.pixelSize), area(lhs.size), sameRefresh(lhs, current) ? 1 : 0)
            < (area(rhs.pixelSize), area(rhs.size), sameRefresh(rhs, current) ? 1 : 0)
    }

    private static func area(_ size: Resolution) -> Int {
        size.width * size.height
    }

    private static func sameRefresh(_ mode: DisplayModeOption, _ current: DisplayModeOption?) -> Bool {
        guard let current else { return false }
        return abs(mode.refreshHz - current.refreshHz) < 0.5
    }
}
