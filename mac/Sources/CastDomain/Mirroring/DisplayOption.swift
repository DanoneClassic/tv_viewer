import Foundation

/// One connected Mac display the user may pick in the settings.
public struct DisplayOption: Sendable, Equatable, Identifiable {
    public let id: UInt32
    /// Backing pixels, which is what the stream is planned from.
    public let size: Resolution
    public let isMain: Bool

    public init(id: UInt32, size: Resolution, isMain: Bool) {
        self.id = id
        self.size = size
        self.isMain = isMain
    }
}

/// The displays connected right now (CoreGraphics on the Mac).
public protocol DisplayList: Sendable {
    /// Main display first, then the others in the system's order.
    func displays() -> [DisplayOption]
}

extension StreamPreferences {
    /// The display id to capture, or nil for the main display: the chosen display while it is
    /// connected, otherwise the main one, so unplugging a screen never fails the stream.
    public func captureDisplayId(among available: [DisplayOption]) -> UInt32? {
        guard let displayId, available.contains(where: { $0.id == displayId }) else { return nil }
        return displayId
    }
}

/// The display the next stream uses, taken from the settings: it is both what the stream is
/// planned from (`CaptureDisplay`) and what the capture is pointed at, so the two never disagree.
public struct PreferredCaptureDisplay: CaptureDisplay {
    private let settings: StreamSettings
    private let displays: any DisplayList

    public init(settings: StreamSettings, displays: any DisplayList) {
        self.settings = settings
        self.displays = displays
    }

    public func pixelSize() -> Resolution? {
        target()?.size
    }

    /// The id of the display that will be captured, the main one included (T8.7 switches its mode).
    public func displayIdToSwitch() -> UInt32? {
        target()?.id
    }

    private func target() -> DisplayOption? {
        let available = displays.displays()
        let chosen = settings.preferences.captureDisplayId(among: available)
        return available.first { $0.id == chosen } ?? available.first { $0.isMain } ?? available.first
    }

    /// The display id for `CaptureConfiguration`; nil captures the main display.
    public func captureDisplayId() -> UInt32? {
        settings.preferences.captureDisplayId(among: displays.displays())
    }
}
