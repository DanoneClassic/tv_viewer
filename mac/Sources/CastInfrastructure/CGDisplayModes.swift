import CastDomain
import CoreGraphics
import Foundation

public enum DisplayModeSwitchError: Error, Equatable {
    /// The display has no mode with that id (it was unplugged, or its modes changed).
    case unknownMode
    case configurationFailed(Int32)
}

/// The `DisplayModes` of this Mac (T8.7): CoreGraphics modes, HiDPI duplicates included. A switch
/// is configured `.forAppOnly`, so macOS restores the user's mode when the app quits or crashes
/// (`.forSession` would keep it until logout).
public struct CGDisplayModes: DisplayModes {
    static let configureOption = CGConfigureOption.forAppOnly

    public init() {}

    /// Without a display (a headless Mac) there is nothing to match.
    static var mainDisplayHasModes: Bool {
        !CGDisplayModes().modes(of: CGMainDisplayID()).isEmpty
    }

    public func modes(of display: UInt32) -> [DisplayModeOption] {
        systemModes(of: display).map(Self.option)
    }

    public func currentMode(of display: UInt32) -> DisplayModeOption? {
        CGDisplayCopyDisplayMode(display).map(Self.option)
    }

    public func switchMode(of display: UInt32, to mode: DisplayModeOption) throws {
        guard let target = systemModes(of: display).first(where: { $0.ioDisplayModeID == mode.id }) else {
            throw DisplayModeSwitchError.unknownMode
        }
        var config: CGDisplayConfigRef?
        try check(CGBeginDisplayConfiguration(&config))
        guard let config else { throw DisplayModeSwitchError.configurationFailed(-1) }
        let configured = CGConfigureDisplayWithDisplayMode(config, display, target, nil)
        guard configured == .success else {
            CGCancelDisplayConfiguration(config)
            throw DisplayModeSwitchError.configurationFailed(configured.rawValue)
        }
        try check(CGCompleteDisplayConfiguration(config, Self.configureOption))
    }

    public func restore() {
        CGRestorePermanentDisplayConfiguration()
    }

    private func systemModes(of display: UInt32) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let all = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? []
        return all.filter { $0.isUsableForDesktopGUI() }
    }

    private func check(_ error: CGError) throws {
        guard error == .success else { throw DisplayModeSwitchError.configurationFailed(error.rawValue) }
    }

    private static func option(_ mode: CGDisplayMode) -> DisplayModeOption {
        DisplayModeOption(
            id: mode.ioDisplayModeID,
            size: Resolution(width: mode.width, height: mode.height),
            pixelSize: Resolution(width: mode.pixelWidth, height: mode.pixelHeight),
            refreshHz: mode.refreshRate)
    }
}
