import Foundation

/// Switches the captured display to the mode `DisplayModeChooser` picks for the TV, and puts the
/// original back when the stream is over (T8.7). Planning a stream again while switched (a retry
/// that connected again) keeps the switch; a switch that fails is ignored and the stream starts
/// in the current mode. Unchecked Sendable: `switched` is only touched under `lock`.
public final class DisplayModeMatcher: @unchecked Sendable {
    private let modes: any DisplayModes
    private let displayId: @Sendable () -> UInt32?
    private let lock = NSLock()
    private var switched = false

    /// `displayId` names the display that will be captured, read when a stream is planned.
    public init(modes: any DisplayModes, displayId: @escaping @Sendable () -> UInt32?) {
        self.modes = modes
        self.displayId = displayId
    }

    public var hasSwitched: Bool { lock.withLock { switched } }

    /// Before the stream is negotiated: the TV's display and the profile's limit decide the mode.
    public func match(tv: Resolution, limit: Resolution) {
        guard let display = displayId() else { return }
        let current = modes.currentMode(of: display)
        guard let chosen = DisplayModeChooser.choose(from: modes.modes(of: display), current: current, tv: tv, limit: limit),
              chosen != current else { return }
        do {
            try modes.switchMode(of: display, to: chosen)
            lock.withLock { switched = true }
        } catch {
            // docs/architecture.md: the stream starts unchanged and nothing is shown.
        }
    }

    public func restore() {
        let wasSwitched = lock.withLock { () -> Bool in
            defer { switched = false }
            return switched
        }
        if wasSwitched { modes.restore() }
    }
}
