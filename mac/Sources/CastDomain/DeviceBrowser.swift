import Foundation

/// Discovers receivers on the LAN (docs/protocol.md §1) and reports them as `DeviceDirectory`
/// events. The stream ends after `stop()`; a later `start()` browses again from scratch (the
/// menu does that after a network change).
public protocol DeviceBrowser: Sendable {
    func start() -> AsyncStream<BrowseEvent>
    func stop()
}
