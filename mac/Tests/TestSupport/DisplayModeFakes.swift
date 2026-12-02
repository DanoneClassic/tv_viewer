import CastDomain
import Foundation

public struct FakeDisplayModeError: Error, Equatable {
    public init() {}
}

/// One display's modes in memory: switching changes the current one, restoring puts the first
/// mode seen back. It is also the `CaptureDisplay`, so a stream is planned from the current mode.
public final class FakeDisplayModes: DisplayModes, CaptureDisplay, @unchecked Sendable {
    public static let displayId: UInt32 = 1
    private let lock = NSLock()
    private let all: [DisplayModeOption]
    private var current: DisplayModeOption
    private let original: DisplayModeOption
    private var failsSwitches: Bool
    private var recordedSwitches: [DisplayModeOption] = []
    private var restoreCount = 0

    public init(modes: [DisplayModeOption], current: DisplayModeOption, failsSwitches: Bool = false) {
        all = modes
        self.current = current
        original = current
        self.failsSwitches = failsSwitches
    }

    public func modes(of display: UInt32) -> [DisplayModeOption] { display == Self.displayId ? all : [] }

    public func currentMode(of display: UInt32) -> DisplayModeOption? {
        lock.withLock { display == Self.displayId ? current : nil }
    }

    public func switchMode(of display: UInt32, to mode: DisplayModeOption) throws {
        try lock.withLock {
            if failsSwitches { throw FakeDisplayModeError() }
            recordedSwitches.append(mode)
            current = mode
        }
    }

    public func restore() {
        lock.withLock {
            restoreCount += 1
            current = original
        }
    }

    public func pixelSize() -> Resolution? { lock.withLock { current.pixelSize } }

    public var switches: [DisplayModeOption] { lock.withLock { recordedSwitches } }
    public var restores: Int { lock.withLock { restoreCount } }
    public var mode: DisplayModeOption { lock.withLock { current } }
}
