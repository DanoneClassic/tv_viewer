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
